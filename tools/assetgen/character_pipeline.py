"""The character reference chain: one text-to-image reference, one single-image
3D reconstruction, then the existing auto-rig command.

This module holds the character-specific *policy*; the provider adapters stay
generic. What it knows that the adapters do not: the subject is one full-body
humanoid in a neutral A-pose whose hands have to survive reconstruction and
auto-rigging. So the image is requested with a pose mode and a transparent
background, the 3D step keeps the pre-remeshed mesh so a remesh that fuses
separated fingers can be told apart from a reconstruction that never separated
them, and no paid 3D job runs until a person has looked at the image.

Two honesty rules, the same as the shield pipeline's:

* The prompt is a FILE whose exact bytes are hashed into the plan digest, so what
  an operator approves is the text that is sent and nothing else.
* Preflight separates what a file can prove (it exists, it is a PNG or JPEG, it is
  large enough) from what only an eye can (fingers separated, wrists bare, limbs
  not joined to the torso). The visual list is reported as requiring a human and
  is never marked passed by this code.
"""

from __future__ import annotations

from pathlib import Path

from .manifest import sha256_file
from .providers.base import ImageInput, JobRequest, TaskType
from .shield_pipeline import MIN_REFERENCE_PIXELS, probe_image

#: Job labels; they select the paid operation name in the adapter's table.
CHARACTER_IMAGE_LABEL = "character_image"
CHARACTER_3D_LABEL = "character_3d"

#: Defaults for the reference image. `pose_mode` and `remove_background` are in
#: the Meshy text-to-image contract as read on 2026-10-24; the adapter validates
#: both and refuses them where the documentation does not list them.
CHARACTER_IMAGE_PARAMETERS: dict = {
    "ai_model": "gpt-image-2",
    "aspect_ratio": "3:4",
    "pose_mode": "a-pose",
    "remove_background": True,
}

#: Defaults for the single-image reconstruction. `save_pre_remeshed_model` is on
#: deliberately: a 30k-triangle remesh can fuse separated fingers, and only the
#: pre-remeshed mesh tells "never separated" from "separated, then merged".
CHARACTER_3D_PARAMETERS: dict = {
    "ai_model": "latest",
    "pose_mode": "a-pose",
    "should_remesh": True,
    "topology": "triangle",
    "target_polycount": 30000,
    "save_pre_remeshed_model": True,
    "should_texture": True,
    "enable_pbr": False,
    "texture_resolution": "2k",
    "target_formats": ["glb"],
    "origin_at": "bottom",
    "multi_view_thumbnails": True,
}

#: Overrides that turn the reconstruction into Meshy Smart Topology (Basic Warrior
#: v2, 2026-10-25). The remesh-only fields are removed, not sent: Smart Topology
#: ignores them, and the adapter refuses them so no request suggests an effect it
#: cannot have. The model version and polycount are given explicitly by the caller.
CHARACTER_3D_SMART_TOPOLOGY_OVERRIDES: dict = {
    "model_type": "smart-topology",
    "should_remesh": None,
    "save_pre_remeshed_model": None,
}

#: What only an eye can verify on the generated image before the paid 3D step.
CHARACTER_IMAGE_VISUAL_CHECKS: tuple[str, ...] = (
    "one full-body humanoid, front view, nothing cropped",
    "neutral A-pose: straight arms held away from the body, legs separated",
    "all ten fingers visible and separated, thumbs held away from the palms",
    "bare hands and bare wrists on both arms; no gloves, bracers or held objects",
    # C2t.6: a functional requirement, not a garment ban. A tunic or a strap is
    # fine as long as it does not stop the rig separating or bending the limbs.
    "clothing, hair and straps do not prevent the separation the rig needs: arms clear "
    "of the torso, legs separable at hip and knee, bare separated fingers and wrists",
    "plain background, no ground shadow, no text",
)

IMAGE_SUFFIXES = frozenset({".png", ".jpg", ".jpeg"})


def load_prompt(path: Path) -> str:
    """The prompt text, exactly as the file holds it apart from outer whitespace."""
    text = Path(path).read_text(encoding="utf-8").strip()
    if not text:
        raise ValueError(f"prompt file is empty: {path}")
    return text


def prompt_identity(path: Path) -> dict:
    """Identity of the prompt as sent: the file's digest and length. No text."""
    resolved = Path(path)
    return {
        "prompt_file": resolved.name,
        "prompt_sha256": sha256_file(resolved),
        "prompt_chars": len(load_prompt(resolved)),
    }


def _merged(defaults: dict, overrides: dict | None) -> dict:
    """Defaults with overrides applied; an override of `None` removes the key."""
    merged = dict(defaults)
    for key, value in (overrides or {}).items():
        if value is None:
            merged.pop(key, None)
        else:
            merged[key] = value
    return merged


def build_character_image_request(
    *,
    provider: str,
    prompt_path: Path,
    prompt_version: str = "",
    parameters: dict | None = None,
) -> JobRequest:
    """The text-to-image request for one unit's reference image."""
    merged = _merged(CHARACTER_IMAGE_PARAMETERS, parameters)
    return JobRequest(
        provider=provider,
        task_type=TaskType.TEXT_TO_IMAGE,
        model_version=str(merged.get("ai_model", CHARACTER_IMAGE_PARAMETERS["ai_model"])),
        prompt_text=load_prompt(prompt_path),
        prompt_version=prompt_version,
        inputs=(),
        parameters=merged,
        label=CHARACTER_IMAGE_LABEL,
    )


def build_character_3d_request(
    *,
    provider: str,
    image_path: Path,
    input_task_id: str | None = None,
    parameters: dict | None = None,
) -> JobRequest:
    """The single-image-to-3D request for a reviewed reference image.

    The local image is always an input, even when `input_task_id` chains from the
    provider's own copy: the plan hashes the bytes a person reviewed, and the
    adapter sends the task id instead of re-uploading when one is given.
    """
    merged = _merged(CHARACTER_3D_PARAMETERS, parameters)
    return JobRequest(
        provider=provider,
        task_type=TaskType.IMAGE_TO_3D,
        model_version=str(merged.get("ai_model", CHARACTER_3D_PARAMETERS["ai_model"])),
        inputs=(ImageInput(order=0, role="character_reference", path=Path(image_path)),),
        parameters=merged,
        label=CHARACTER_3D_LABEL,
        input_task_id=input_task_id or None,
    )


def preflight_character_image(path: Path) -> dict:
    """Mechanical checks on the reference image. The visual checks are listed,
    reported as requiring a human, and never claimed by this function."""
    resolved = Path(path)
    checks: list[dict] = []
    exists = resolved.is_file()
    checks.append(
        {"name": "image_exists", "verdict": "PASS" if exists else "FAIL", "detail": str(resolved)}
    )
    suffix_ok = resolved.suffix.lower() in IMAGE_SUFFIXES
    checks.append(
        {
            "name": "image_format",
            "verdict": "PASS" if suffix_ok else "FAIL",
            "detail": f"{resolved.suffix or 'no suffix'} (accepted: .png, .jpg, .jpeg)",
        }
    )
    size, alpha = probe_image(resolved) if exists else (None, None)
    big_enough = bool(size and min(size) >= MIN_REFERENCE_PIXELS)
    checks.append(
        {
            "name": "image_resolution",
            "verdict": "PASS" if big_enough else "FAIL",
            "detail": f"{size} vs minimum {MIN_REFERENCE_PIXELS} px on the short side",
            "measured": {"pixel_size": list(size) if size else None, "has_alpha": alpha},
        }
    )
    blocking = [c["name"] for c in checks if c["verdict"] != "PASS"]
    return {
        "mechanical_verdict": "PASS" if not blocking else "FAIL",
        "upload_allowed": not blocking,
        "blocking_checks": blocking,
        "checks": checks,
        "visual_checks_requiring_human": list(CHARACTER_IMAGE_VISUAL_CHECKS),
    }
