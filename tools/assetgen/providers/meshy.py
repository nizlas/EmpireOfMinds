"""Meshy adapter.

Verified against the official documentation on 2026-08-25:
  https://docs.meshy.ai/en/api/image-to-image
  https://docs.meshy.ai/en/api/multi-image-to-3d
  https://docs.meshy.ai/en/api/changelog

Contract facts this adapter depends on:
  * Base URL `https://api.meshy.ai`; `Authorization: Bearer <key>`.
  * Task creation is asynchronous and answers `{"result": "<task_id>"}`.
  * Lifecycle `PENDING -> IN_PROGRESS -> SUCCEEDED | FAILED | CANCELED`.
  * Image endpoints take a CONCRETE `ai_model` (the nano-banana family or
    gpt-image-2). `latest` is a 3D-only alias and currently resolves to Meshy 7.
  * `generate_multi_view` cannot be combined with `aspect_ratio`.
  * Generated assets are retained for 3 days, and output URLs are signed, so
    everything must be downloaded immediately.
  * Every GET carries `consumed_credits`, which is the only honest credit figure.

Re-read on 2026-10-24 for the character chain (C2t.5):
  https://docs.meshy.ai/en/api/text-to-image
  https://docs.meshy.ai/en/api/image-to-3d
  * `pose_mode` (`a-pose` | `t-pose`, omitted otherwise) is documented for
    text-to-image and for single-image-to-3D. It is refused for the other task
    types rather than assumed.
  * `remove_background` (boolean) is documented for text-to-image only.

Re-read on 2026-10-25 for Smart Topology (Basic Warrior v2):
  https://docs.meshy.ai/en/api/image-to-3d
  https://docs.meshy.ai/en/api/pricing
  * image-to-3d `model_type`: `standard` (default) or `smart-topology`
    (`lowpoly` is deprecated and not accepted here). Smart Topology picks its
    model with `ai_model` `meshy-t2` or `meshy-t2.5`, accepts only
    `topology: triangle`, and ignores `should_remesh`, `save_pre_remeshed_model`
    and `decimation_mode`; `target_polycount` is 100-15000 (meshy-t2) or
    100-30000 (meshy-t2.5). `image_enhancement` and `remove_lighting` answer 400.
  * Price with texture: 15 credits (2K or 4K), 20 at 8K; 5 untextured.
"""

from __future__ import annotations

import base64
import json
import mimetypes
from dataclasses import dataclass, field
from pathlib import Path

from ..artifact_paths import write_verified_bytes
from ..capability import OperationClass
from ..capability import require as require_capability
from ..endpoint import parse_endpoint
from ..errors import ErrorKind, ProviderError, classify_http_status
from ..live_gate import credential_state
from ..secret_guard import Credential, load_credential
from ..transport import (
    NO_RETRY,
    HttpRequest,
    HttpResponse,
    HttpTransport,
    RetryPolicy,
    parse_retry_after,
    send_with_retry,
)
from .base import (
    AuthSmokeResult,
    JobRequest,
    OutputUrl,
    ProviderTaskState,
    TaskStatus,
    TaskType,
)

PROVIDER_NAME = "meshy"
CREDENTIAL_ENV_VAR = "MESHY_API_KEY"
DEFAULT_BASE_URL = "https://api.meshy.ai"
BASE_URL_ENV_VAR = "MESHY_API_BASE"

#: The paid operations this adapter can perform, named the same way the plan
#: builder names them. One table means a capability's scope and a plan's
#: `operation` cannot drift apart, which is what would let an approval for one
#: paid job authorize another.
PAID_OPERATIONS: dict[str, str] = {
    "shield_multiview": "shield_multiview_image",
    "shield_candidate_3d": "shield_multi_image_to_3d",
    # The character chain (C2t.5): one reference image, one reconstruction.
    "character_image": "character_text_to_image",
    "character_3d": "character_image_to_3d",
}


def paid_operation_name(request) -> str:
    """The plan/capability operation name for a paid request."""
    label = str(getattr(request, "label", "") or "")
    if label in PAID_OPERATIONS:
        return PAID_OPERATIONS[label]
    return f"{PROVIDER_NAME}_{request.task_type.value}"

#: Neutral task type -> documented endpoint path.
ENDPOINTS: dict[TaskType, str] = {
    TaskType.TEXT_TO_IMAGE: "/openapi/v1/text-to-image",
    TaskType.IMAGE_TO_IMAGE: "/openapi/v1/image-to-image",
    TaskType.IMAGE_TO_3D: "/openapi/v1/image-to-3d",
    TaskType.IMAGES_TO_3D: "/openapi/v1/multi-image-to-3d",
}

IMAGE_TASK_TYPES = frozenset({TaskType.TEXT_TO_IMAGE, TaskType.IMAGE_TO_IMAGE})
MODEL_3D_TASK_TYPES = frozenset({TaskType.IMAGE_TO_3D, TaskType.IMAGES_TO_3D})

IMAGE_MODELS = ("nano-banana", "nano-banana-2", "nano-banana-pro", "gpt-image-2")
MODEL_3D_MODELS = ("meshy-5", "meshy-6", "meshy-7", "latest")
#: image-to-3d `model_type` values accepted here, and the Smart Topology models
#: with their documented target_polycount ranges.
MODEL_TYPES = ("standard", "smart-topology")
SMART_TOPOLOGY_MODELS: dict[str, tuple[int, int]] = {
    "meshy-t2": (100, 15_000),
    "meshy-t2.5": (100, 30_000),
}
#: Fields Smart Topology ignores (sending them would only suggest an effect)
#: or refuses with 400.
SMART_TOPOLOGY_REFUSED = (
    "should_remesh",
    "save_pre_remeshed_model",
    "decimation_mode",
    "image_enhancement",
    "remove_lighting",
)
#: Models that accept image_enhancement / remove_lighting / 4k+ textures.
MODERN_3D_MODELS = frozenset({"meshy-6", "meshy-7", "latest"})
TEXTURE_RESOLUTIONS = ("2k", "4k", "8k")
TOPOLOGIES = ("quad", "triangle")
SUPPORTED_IMAGE_SUFFIXES = frozenset({".jpg", ".jpeg", ".png"})
#: `pose_mode` as documented on 2026-10-24: text-to-image and image-to-3d only.
POSE_MODES = ("a-pose", "t-pose")
POSE_MODE_TASK_TYPES = frozenset({TaskType.TEXT_TO_IMAGE, TaskType.IMAGE_TO_3D})

STATUS_MAP: dict[str, TaskStatus] = {
    "PENDING": TaskStatus.PENDING,
    "IN_PROGRESS": TaskStatus.IN_PROGRESS,
    "SUCCEEDED": TaskStatus.SUCCEEDED,
    "FAILED": TaskStatus.FAILED,
    "CANCELED": TaskStatus.CANCELED,
    "CANCELLED": TaskStatus.CANCELED,
}

#: Documented credit cost, used only for dry-run estimates. The authoritative
#: figure is `consumed_credits` on the task GET.
CREDIT_ESTIMATES: dict[tuple[TaskType, str], int] = {
    (TaskType.TEXT_TO_IMAGE, "nano-banana"): 3,
    (TaskType.TEXT_TO_IMAGE, "nano-banana-2"): 6,
    (TaskType.TEXT_TO_IMAGE, "nano-banana-pro"): 9,
    (TaskType.TEXT_TO_IMAGE, "gpt-image-2"): 9,
    (TaskType.IMAGE_TO_IMAGE, "nano-banana"): 3,
    (TaskType.IMAGE_TO_IMAGE, "nano-banana-2"): 6,
    (TaskType.IMAGE_TO_IMAGE, "nano-banana-pro"): 9,
    (TaskType.IMAGE_TO_IMAGE, "gpt-image-2"): 12,
}
#: Multi-image / image to 3D with texturing on a current model.
CREDIT_ESTIMATE_3D_TEXTURED = 30
CREDIT_ESTIMATE_3D_UNTEXTURED = 20
#: Smart Topology (meshy-t2 / meshy-t2.5), image to 3D.
CREDIT_ESTIMATE_SMART_TEXTURED = 15
CREDIT_ESTIMATE_SMART_TEXTURED_8K = 20
CREDIT_ESTIMATE_SMART_UNTEXTURED = 5


def image_data_uri(path: Path) -> str:
    """Inline a local image as a base64 data URI.

    Documented as accepted anywhere an image URL is accepted, which keeps local
    reference art out of any public bucket.
    """
    suffix = path.suffix.lower()
    if suffix not in SUPPORTED_IMAGE_SUFFIXES:
        raise ProviderError(
            ErrorKind.INVALID_REQUEST,
            f"{path.name}: Meshy accepts only .jpg/.jpeg/.png images, got {suffix or 'no suffix'}",
            provider=PROVIDER_NAME,
        )
    mime = mimetypes.types_map.get(suffix, "image/png")
    payload = base64.b64encode(path.read_bytes()).decode("ascii")
    return f"data:{mime};base64,{payload}"


@dataclass
class MeshyProvider:
    transport: HttpTransport
    retry_policy: RetryPolicy = field(default_factory=RetryPolicy)
    require_credential: bool = True
    base_url: str = ""
    name: str = PROVIDER_NAME

    def __post_init__(self) -> None:
        import os

        self.base_url = (self.base_url or os.environ.get(BASE_URL_ENV_VAR, "") or DEFAULT_BASE_URL).rstrip("/")
        self._credential: Credential | None = None
        # See the note in the Uthana adapter: constructing an adapter must not
        # read a key, because every offline command constructs one.
        if self.require_credential:
            load_credential(CREDENTIAL_ENV_VAR, required=True)

    # ------------------------------------------------------------------ identity

    @property
    def credential_env_var(self) -> str:
        return CREDENTIAL_ENV_VAR

    @property
    def has_credential(self) -> bool:
        """`present`/`missing` only: the value is never materialised here."""
        return credential_state(CREDENTIAL_ENV_VAR) == "present"

    def supports(self, task_type: TaskType) -> bool:
        return task_type in ENDPOINTS

    def paid_operation_name(self, request: JobRequest) -> str:
        """The operation name a plan and a capability must both use."""
        return paid_operation_name(request)

    def endpoint_for(self, task_type: TaskType) -> str:
        self._require_supported(task_type)
        return ENDPOINTS[task_type]

    def model_version_for(self, request: JobRequest) -> str:
        return self._effective_model(request)

    # ---------------------------------------------------------------- validation

    def validate_request(self, request: JobRequest) -> None:
        """Reject anything the documented contract would reject, before spending."""
        self._require_supported(request.task_type)
        model = self._effective_model(request)
        params = dict(request.parameters)

        # Fields that entered the contract after the first verification. Each is
        # accepted only for the task types whose documentation lists it; anywhere
        # else it is refused before spending rather than sent on a guess.
        if "pose_mode" in params:
            pose = params["pose_mode"]
            if request.task_type not in POSE_MODE_TASK_TYPES:
                self._invalid(
                    "pose_mode is documented only for text_to_image and image_to_3d, "
                    f"not for {request.task_type.value}"
                )
            if pose not in POSE_MODES:
                self._invalid(
                    f"pose_mode {pose!r} invalid; expected one of {', '.join(POSE_MODES)}"
                )
        if "remove_background" in params:
            if request.task_type is not TaskType.TEXT_TO_IMAGE:
                self._invalid("remove_background is documented only for text_to_image")
            if not isinstance(params["remove_background"], bool):
                self._invalid("remove_background must be a boolean")

        if request.task_type in IMAGE_TASK_TYPES:
            if model not in IMAGE_MODELS:
                self._invalid(
                    f"ai_model {model!r} is not valid for {request.task_type.value}; "
                    f"expected one of {', '.join(IMAGE_MODELS)}"
                )
            if not request.prompt_text.strip():
                self._invalid(f"{request.task_type.value} requires a non-empty prompt")
            if params.get("generate_multi_view") and "aspect_ratio" in params:
                self._invalid("generate_multi_view cannot be combined with aspect_ratio")
            if request.task_type == TaskType.IMAGE_TO_IMAGE:
                if not 1 <= len(request.inputs) <= 5:
                    self._invalid(
                        f"image_to_image needs 1-5 reference images, got {len(request.inputs)}"
                    )
        elif _is_smart_topology(params):
            self._validate_smart_topology(request, model, params)
        else:
            if "model_type" in params and params["model_type"] not in MODEL_TYPES:
                self._invalid(
                    f"model_type {params['model_type']!r} invalid; expected one of {', '.join(MODEL_TYPES)}"
                )
            if model not in MODEL_3D_MODELS:
                self._invalid(
                    f"ai_model {model!r} is not valid for {request.task_type.value}; "
                    f"expected one of {', '.join(MODEL_3D_MODELS)}"
                )
            if request.task_type == TaskType.IMAGES_TO_3D:
                if request.input_task_id is None and not 1 <= len(request.inputs) <= 4:
                    self._invalid(
                        "images_to_3d needs either input_task_id or 1-4 images, "
                        f"got {len(request.inputs)} images"
                    )
            elif request.input_task_id is None and len(request.inputs) != 1:
                self._invalid(f"image_to_3d needs exactly 1 image, got {len(request.inputs)}")

            resolution = params.get("texture_resolution")
            if resolution is not None:
                if resolution not in TEXTURE_RESOLUTIONS:
                    self._invalid(
                        f"texture_resolution {resolution!r} invalid; "
                        f"expected one of {', '.join(TEXTURE_RESOLUTIONS)}"
                    )
                if resolution in ("4k", "8k") and model not in MODERN_3D_MODELS:
                    self._invalid(
                        f"texture_resolution {resolution!r} requires ai_model meshy-6, meshy-7 or latest"
                    )
            topology = params.get("topology")
            if topology is not None and topology not in TOPOLOGIES:
                self._invalid(f"topology {topology!r} invalid; expected one of {', '.join(TOPOLOGIES)}")
            polycount = params.get("target_polycount")
            if polycount is not None and not 100 <= int(polycount) <= 300_000:
                self._invalid(f"target_polycount {polycount} outside the documented range 100-300000")
            if params.get("save_pre_remeshed_model") and not params.get("should_remesh"):
                self._invalid(
                    "save_pre_remeshed_model only returns pre_remeshed_glb when should_remesh is true"
                )
            if params.get("enable_pbr") and params.get("should_texture") is False:
                self._invalid("enable_pbr requires should_texture to stay true")
            for modern_only in ("image_enhancement", "remove_lighting"):
                if modern_only in params and model not in MODERN_3D_MODELS:
                    self._invalid(
                        f"{modern_only} is only supported for ai_model meshy-6, meshy-7 or latest"
                    )

        for image in request.inputs:
            if not image.path.is_file():
                self._invalid(f"input image not found: {image.path}")
            if image.path.suffix.lower() not in SUPPORTED_IMAGE_SUFFIXES:
                self._invalid(
                    f"{image.path.name}: unsupported image format {image.path.suffix!r}; "
                    "Meshy accepts .jpg/.jpeg/.png"
                )

    def _validate_smart_topology(self, request: JobRequest, model: str, params: dict) -> None:
        """Smart Topology as documented on 2026-10-25: single-image only, an explicit
        Smart Topology model (never `latest`), triangles, the model's polycount range."""
        if request.task_type is not TaskType.IMAGE_TO_3D:
            self._invalid("model_type smart-topology is documented only for image_to_3d")
        if model not in SMART_TOPOLOGY_MODELS:
            self._invalid(
                f"model_type smart-topology needs an explicit ai_model "
                f"({', '.join(SMART_TOPOLOGY_MODELS)}), got {model!r}"
            )
        if request.input_task_id is None and len(request.inputs) != 1:
            self._invalid(f"image_to_3d needs exactly 1 image, got {len(request.inputs)}")
        for refused in SMART_TOPOLOGY_REFUSED:
            if refused in params:
                self._invalid(f"{refused} is ignored or refused by model_type smart-topology; omit it")
        if params.get("topology", "triangle") != "triangle":
            self._invalid("model_type smart-topology accepts only topology triangle")
        low, high = SMART_TOPOLOGY_MODELS[model]
        polycount = params.get("target_polycount")
        if polycount is None:
            self._invalid("model_type smart-topology needs an explicit target_polycount")
        if not low <= int(polycount) <= high:
            self._invalid(f"target_polycount {polycount} outside the documented {model} range {low}-{high}")
        resolution = params.get("texture_resolution")
        if resolution is not None and resolution not in TEXTURE_RESOLUTIONS:
            self._invalid(
                f"texture_resolution {resolution!r} invalid; expected one of {', '.join(TEXTURE_RESOLUTIONS)}"
            )
        if params.get("enable_pbr") and params.get("should_texture") is False:
            self._invalid("enable_pbr requires should_texture to stay true")

    def estimate_credits(self, request: JobRequest) -> int | None:
        model = self._effective_model(request)
        if request.task_type in IMAGE_TASK_TYPES:
            return CREDIT_ESTIMATES.get((request.task_type, model))
        if _is_smart_topology(request.parameters):
            if request.parameters.get("should_texture", True) is False:
                return CREDIT_ESTIMATE_SMART_UNTEXTURED
            if request.parameters.get("texture_resolution") == "8k":
                return CREDIT_ESTIMATE_SMART_TEXTURED_8K
            return CREDIT_ESTIMATE_SMART_TEXTURED
        textured = request.parameters.get("should_texture", True)
        return CREDIT_ESTIMATE_3D_TEXTURED if textured else CREDIT_ESTIMATE_3D_UNTEXTURED

    def describe_submission(self, request: JobRequest) -> dict:
        """What submit() would send, with image payloads summarised not inlined."""
        body = self._build_body(request, inline_images=False)
        return {
            "method": "POST",
            "url": f"{self.base_url}{self.endpoint_for(request.task_type)}",
            "auth": f"Bearer <{CREDENTIAL_ENV_VAR}>",
            "body": body,
            "estimated_credits": self.estimate_credits(request),
            "paid": True,
        }

    # --------------------------------------------------------------- operations

    def auth_smoke(self, capability=None) -> AuthSmokeResult:
        """GET /openapi/v1/balance - documented, read-only and free.

        Free of charge is not free of policy: this call proves a credential works
        and is real traffic on a billed account, so it needs `--live` and the
        machine opt-in like any other network read.
        """
        self._authorize(capability, "auth_smoke", OperationClass.NETWORK_READ)
        if not self.has_credential:
            return AuthSmokeResult(
                provider=self.name,
                ok=False,
                message=f"{CREDENTIAL_ENV_VAR} is not set",
                detail={"blocked": "BLOCKED_MISSING_CREDENTIAL"},
            )
        response = self._send(
            HttpRequest(
                method="GET",
                url=f"{self.base_url}/openapi/v1/balance",
                headers=self._headers(),
                capability=capability,
            )
        )
        payload = response.json()
        return AuthSmokeResult(
            provider=self.name,
            ok=True,
            detail={"balance": payload.get("balance")},
            message="balance endpoint reachable",
        )

    def submit(self, request: JobRequest, capability=None) -> tuple[str, dict]:
        # The review (BLOCKER 2) measured both shield submits creating paid Meshy
        # tasks with `--live` and the opt-in but NO plan confirmation and no ledger
        # claim. A paid capability cannot exist without both, so demanding one here
        # closes that path structurally rather than by adding a fourth check.
        self._authorize(capability, paid_operation_name(request), OperationClass.PAID_CREATE)
        self.validate_request(request)
        body = self._build_body(request, inline_images=True)
        response = self._send(
            HttpRequest(
                method="POST",
                url=f"{self.base_url}{self.endpoint_for(request.task_type)}",
                headers=self._headers(json_body=True),
                body=json.dumps(body).encode("utf-8"),
                capability=capability,
            ),
            retry=False,
        )
        payload = response.json()
        task_id = payload.get("result")
        if not isinstance(task_id, str) or not task_id:
            raise ProviderError(
                ErrorKind.CONTRACT,
                "Task creation response did not contain a string 'result' task id",
                provider=self.name,
                status=response.status,
            )
        return task_id, {"http_status": response.status, "result": task_id}

    def fetch(
        self, task_type: TaskType, provider_task_id: str, capability=None
    ) -> ProviderTaskState:
        self._authorize(capability, "poll", OperationClass.NETWORK_READ)
        endpoint = self.endpoint_for(task_type)
        response = self._send(
            HttpRequest(
                method="GET",
                url=f"{self.base_url}{endpoint}/{provider_task_id}",
                headers=self._headers(),
                capability=capability,
            )
        )
        return self._parse_task(task_type, provider_task_id, response.json())

    def cancel(self, task_type: TaskType, provider_task_id: str, capability=None) -> dict:
        """DELETE removes the task and its data. Only ever an explicit command."""
        self._authorize(capability, "cancel", OperationClass.REMOTE_MUTATION)
        endpoint = self.endpoint_for(task_type)
        response = self._send(
            HttpRequest(
                method="DELETE",
                url=f"{self.base_url}{endpoint}/{provider_task_id}",
                headers=self._headers(),
                capability=capability,
            )
        )
        return {"http_status": response.status}

    def download(self, url: str, destination: Path, capability=None) -> int:
        """Fetch a signed artifact URL. Signed URLs expire; classify that clearly.

        No credential is attached: the URL's own signature is the authorization,
        which is why this one request may legitimately leave the API origin.
        """
        self._authorize(capability, "download", OperationClass.NETWORK_READ)
        response = self.transport.send(
            HttpRequest(method="GET", url=url, timeout_s=300.0, capability=capability)
        )
        if response.status in (403, 404, 410):
            raise ProviderError(
                ErrorKind.EXPIRED_URL,
                f"Artifact URL is no longer valid (HTTP {response.status}); "
                "re-fetch the task to obtain a fresh signed URL",
                provider=self.name,
                status=response.status,
            )
        error = self._classify(response)
        if error is not None:
            raise error
        write_verified_bytes(destination, response.body)
        return len(response.body)

    # ------------------------------------------------------------------ internals

    def _authorize(self, capability, operation: str, operation_class: OperationClass):
        """Refuse before any credential read, body build or send."""
        return require_capability(
            capability,
            provider=self.name,
            operation=operation,
            operation_class=operation_class,
            endpoint=self.endpoint_identity(),
        )

    def endpoint_identity(self):
        """The normalised destination this adapter will actually use."""
        return parse_endpoint(self.name, self.base_url, require_https=False)

    def _require_supported(self, task_type: TaskType) -> None:
        if task_type not in ENDPOINTS:
            raise ProviderError(
                ErrorKind.INVALID_REQUEST,
                f"{self.name} does not implement task type {task_type.value}",
                provider=self.name,
            )

    def _invalid(self, message: str) -> None:
        raise ProviderError(ErrorKind.INVALID_REQUEST, message, provider=self.name)

    def _effective_model(self, request: JobRequest) -> str:
        explicit = request.parameters.get("ai_model")
        if isinstance(explicit, str) and explicit:
            return explicit
        return request.model_version

    def _headers(self, *, json_body: bool = False) -> dict[str, str]:
        """The one place a credential value is read. Only reached on a live call."""
        if self._credential is None:
            self._credential = load_credential(CREDENTIAL_ENV_VAR, required=False)
        if self._credential is None:
            raise ProviderError(
                ErrorKind.AUTH,
                f"{CREDENTIAL_ENV_VAR} is not set",
                provider=self.name,
            )
        headers = {"Authorization": f"Bearer {self._credential.value}"}
        if json_body:
            headers["Content-Type"] = "application/json"
        return headers

    def _classify(self, response: HttpResponse) -> ProviderError | None:
        if 200 <= response.status < 300:
            return None
        message = ""
        try:
            message = str(response.json().get("message", ""))
        except ProviderError:
            message = response.text()[:500]
        error = classify_http_status(response.status, provider=self.name, body_text=message)
        if error.kind is ErrorKind.RATE_LIMIT:
            error.retry_after_s = parse_retry_after(response)
        return error

    def _send(self, request: HttpRequest, *, retry: bool = True) -> HttpResponse:
        """Send a request. `retry=False` is mandatory for anything that creates.

        A transport failure or a 5xx on a create is AMBIGUOUS - the task may
        already exist and be billable - so retrying it risks paying twice for one
        approved unit of work. Meshy exposes no idempotency key for task
        creation, so the ambiguity is reported rather than retried away.
        """
        response, _retries = send_with_retry(
            self.transport,
            request,
            policy=self.retry_policy if retry else NO_RETRY,
            provider=self.name,
            classify=self._classify,
        )
        return response

    def _build_body(self, request: JobRequest, *, inline_images: bool) -> dict:
        params = dict(request.parameters)
        model = self._effective_model(request)
        body: dict = {"ai_model": model}
        body.update({k: v for k, v in params.items() if k != "ai_model"})

        ordered = sorted(request.inputs, key=lambda item: item.order)

        if request.task_type == TaskType.TEXT_TO_IMAGE:
            body["prompt"] = request.prompt_text
        elif request.task_type == TaskType.IMAGE_TO_IMAGE:
            body["prompt"] = request.prompt_text
            body["reference_image_urls"] = self._image_payload(ordered, inline_images)
        elif request.task_type == TaskType.IMAGE_TO_3D:
            if request.input_task_id:
                body["input_task_id"] = request.input_task_id
            else:
                body["image_url"] = self._image_payload(ordered, inline_images)[0]
        elif request.task_type == TaskType.IMAGES_TO_3D:
            if request.input_task_id:
                body["input_task_id"] = request.input_task_id
            else:
                body["image_urls"] = self._image_payload(ordered, inline_images)
        return body

    def _image_payload(self, ordered_inputs, inline_images: bool) -> list[str]:
        if inline_images:
            return [image_data_uri(item.path) for item in ordered_inputs]
        return [f"<data-uri:{item.role}:{item.path.name}>" for item in ordered_inputs]

    def _parse_task(self, task_type: TaskType, provider_task_id: str, payload: dict) -> ProviderTaskState:
        raw_status = str(payload.get("status", "")).upper()
        if raw_status not in STATUS_MAP:
            raise ProviderError(
                ErrorKind.CONTRACT,
                f"Unknown task status {raw_status!r} for task {provider_task_id}",
                provider=self.name,
            )
        status = STATUS_MAP[raw_status]
        task_error = payload.get("task_error") or {}
        error_message = str(task_error.get("message", "") or "")

        outputs: list[OutputUrl] = []
        if status is TaskStatus.SUCCEEDED:
            outputs = self._collect_outputs(task_type, payload)
            if not outputs:
                raise ProviderError(
                    ErrorKind.MISSING_OUTPUT,
                    f"Task {provider_task_id} reported SUCCEEDED but returned no downloadable output",
                    provider=self.name,
                )

        credits = payload.get("consumed_credits")
        return ProviderTaskState(
            provider_task_id=provider_task_id,
            status=status,
            progress=int(payload.get("progress") or 0),
            error_message=error_message,
            reported_credits=int(credits) if isinstance(credits, (int, float)) else None,
            outputs=tuple(outputs),
            raw=_response_summary(payload),
        )

    def _collect_outputs(self, task_type: TaskType, payload: dict) -> list[OutputUrl]:
        outputs: list[OutputUrl] = []

        if task_type in IMAGE_TASK_TYPES:
            for index, url in enumerate(payload.get("image_urls") or []):
                if isinstance(url, str) and url:
                    outputs.append(
                        OutputUrl(
                            kind=f"image_view_{index + 1}",
                            url=url,
                            suggested_filename=f"view_{index + 1}.png",
                        )
                    )
        else:
            model_urls = payload.get("model_urls") or {}
            for key, kind, filename in (
                ("glb", "model_glb", "model.glb"),
                ("pre_remeshed_glb", "model_pre_remeshed_glb", "model_pre_remeshed.glb"),
                ("fbx", "model_fbx", "model.fbx"),
                ("obj", "model_obj", "model.obj"),
            ):
                url = model_urls.get(key)
                if isinstance(url, str) and url:
                    outputs.append(OutputUrl(kind=kind, url=url, suggested_filename=filename))

            for index, texture in enumerate(payload.get("texture_urls") or []):
                if not isinstance(texture, dict):
                    continue
                for map_name, url in sorted(texture.items()):
                    if isinstance(url, str) and url:
                        outputs.append(
                            OutputUrl(
                                kind=f"texture_{map_name}_{index}",
                                url=url,
                                suggested_filename=f"texture_{index}_{map_name}.png",
                            )
                        )

        thumbnail = payload.get("thumbnail_url")
        if isinstance(thumbnail, str) and thumbnail:
            outputs.append(
                OutputUrl(kind="thumbnail", url=thumbnail, suggested_filename="thumbnail.png")
            )
        alpha = payload.get("alpha_thumbnail_url")
        if isinstance(alpha, str) and alpha:
            outputs.append(
                OutputUrl(
                    kind="thumbnail_alpha",
                    url=alpha,
                    suggested_filename="thumbnail_alpha.png",
                )
            )
        thumbnails = payload.get("thumbnail_urls") or {}
        if isinstance(thumbnails, dict):
            for view in ("front", "right", "back", "left"):
                url = thumbnails.get(view)
                if isinstance(url, str) and url:
                    outputs.append(
                        OutputUrl(
                            kind=f"thumbnail_{view}",
                            url=url,
                            suggested_filename=f"thumbnail_{view}.png",
                        )
                    )
        return outputs


def _is_smart_topology(params) -> bool:
    return params.get("model_type") == "smart-topology"


def _response_summary(payload: dict) -> dict:
    """Keep the audit trail small: signed URLs are volatile, so store shapes."""
    return {
        "id": payload.get("id"),
        "type": payload.get("type"),
        "status": payload.get("status"),
        "progress": payload.get("progress"),
        "created_at": payload.get("created_at"),
        "started_at": payload.get("started_at"),
        "finished_at": payload.get("finished_at"),
        "consumed_credits": payload.get("consumed_credits"),
        "preceding_tasks": payload.get("preceding_tasks"),
        "task_error": payload.get("task_error"),
        "returned_output_keys": sorted(
            list((payload.get("model_urls") or {}).keys())
            + [f"image_urls[{len(payload.get('image_urls') or [])}]"]
            + sorted((payload.get("thumbnail_urls") or {}).keys())
        ),
    }
