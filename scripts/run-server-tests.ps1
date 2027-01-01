# Empire of Minds — server pytest runner with optional profiles.
# Usage (from repo root):
#   .\scripts\run-server-tests.ps1              # full suite (same as pytest -q in server/)
#   .\scripts\run-server-tests.ps1 full
#   .\scripts\run-server-tests.ps1 smoke
#   .\scripts\run-server-tests.ps1 cloud
#   .\scripts\run-server-tests.ps1 slice c13a
#   .\scripts\run-server-tests.ps1 presentation  # Godot-only; exits 0 with message
# Profile policy: docs/TESTING.md (T2 — prefer slice for focused slices; full only when requested/deploy).

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ServerDir = Join-Path $RepoRoot "server"

$Script:SupportedSlices = @("c13a", "c14b", "c14d", "n5", "n6", "n7", "n8a", "n8b", "n8c")

$Script:SliceTests = @{
	"c13a" = @(
		"tests/test_seats.py"
		"tests/test_seat_token_flow.py"
	)
	"n5" = @(
		"tests/test_world_map_loader.py"
		"tests/test_map_content_packaging.py"
	)
	"n6" = @(
		"tests/test_world_map_match_v3.py"
		"tests/test_world_map_loader.py"
		"tests/test_lobby_list.py"
		"tests/test_action_status_gate.py"
	)
	"n7" = @(
		"tests/test_world_map_actions_v3.py"
		"tests/test_world_movement_points_v3.py"
		"tests/test_world_combat_v3.py"
		"tests/test_world_wounded_strength_v3.py"
		"tests/test_world_tile_slots_v3.py"
		"tests/test_world_city_combat_v3.py"
		"tests/test_world_high_ground_v3.py"
		"tests/test_world_sight_v3.py"
		"tests/test_world_player_view_v3.py"
		"tests/test_combat_rules.py"
		"tests/test_world_legal_actions_v3.py"
		"tests/test_world_map_match_v3.py"
	)
	"n8a" = @(
		"tests/test_world_city_economy_v3.py"
		"tests/test_world_territory_v3.py"
		"tests/test_world_found_city_v3.py"
		"tests/test_world_legal_actions_v3.py"
		"tests/test_world_map_match_v3.py"
		"tests/test_city_rules_canonical.py"
	)
	"n8b" = @(
		"tests/test_world_set_city_production_v3.py"
		"tests/test_world_found_city_v3.py"
		"tests/test_world_legal_actions_v3.py"
		"tests/test_world_map_actions_v3.py"
		"tests/test_city_rules_canonical.py"
	)
	"n8c" = @(
		"tests/test_world_food_buildings_v3.py"
		"tests/test_world_archive_hut_v3.py"
		"tests/test_world_research_hearth_v3.py"
		"tests/test_world_bronze_chain_v3.py"
		"tests/test_world_victory_v3.py"
		"tests/test_world_production_v3.py"
		"tests/test_city_rules_canonical.py"
		"tests/test_world_set_city_production_v3.py"
		"tests/test_world_map_actions_v3.py"
	)
	"c14b" = @(
		"tests/test_lobby_list.py"
		"tests/test_seat_claim.py"
		"tests/test_seats.py"
		"tests/test_display_name.py"
	)
	"c14d" = @(
		"tests/test_faction_display_names_c14d4e.py"
		"tests/test_player_factions_c14d4g.py"
		"tests/test_faction_select.py"
		"tests/test_seat_ready.py"
		"tests/test_auto_start.py"
		"tests/test_action_status_gate.py"
		"tests/test_seat_claim.py"
		"tests/test_seats.py"
		"tests/test_lobby_list.py"
	)
}

$Script:SmokeTests = @(
	"tests/test_end_turn_flow.py"
	"tests/test_legal_actions_endpoint.py"
)

$Script:CloudTests = @(
	"tests/test_api_create_match_v2.py"
	"tests/test_move_unit_flow.py"
	"tests/test_end_turn_flow.py"
	"tests/test_found_city_flow.py"
	"tests/test_set_city_production_flow.py"
	"tests/test_attack_unit_flow.py"
	"tests/test_combat_rules.py"
	"tests/test_legal_actions_endpoint.py"
	"tests/test_production_tick_flow.py"
	"tests/test_food_growth_tick_flow.py"
	"tests/test_science_tick_flow.py"
	"tests/test_snapshot_v2.py"
	"tests/test_player_visibility.py"
	"tests/test_player_visibility_flow.py"
	"tests/test_seats.py"
	"tests/test_seat_token_flow.py"
	"tests/test_lobby_list.py"
	"tests/test_seat_claim.py"
)

function Show-ServerTestUsage {
	Write-Host @"
Usage (from repo root):
  .\scripts\run-server-tests.ps1 [profile] [slice_id]

Profiles:
  full          Run all server tests (default when no args)
  smoke         Fast sanity: health/create, legal-actions
  cloud         Cloud authority / API integration tests
  slice <id>    Focused slice tests (supported: $($Script:SupportedSlices -join ', '))
  presentation  Not supported on server (use run-godot-tests.ps1 presentation)
"@
}

function Resolve-ServerProfile {
	param([string[]]$Argv)

	if ($Argv.Count -eq 0) {
		return @{ Name = "full"; Paths = $null }
	}
	if ($Argv.Count -eq 1) {
		$name = $Argv[0].ToLowerInvariant()
		switch ($name) {
			"full" { return @{ Name = "full"; Paths = $null } }
			"smoke" { return @{ Name = "smoke"; Paths = $Script:SmokeTests } }
			"cloud" { return @{ Name = "cloud"; Paths = $Script:CloudTests } }
			"presentation" { return @{ Name = "presentation"; Paths = @() } }
			"slice" {
				Write-Host "ERROR: slice profile requires a slice id (e.g. slice c13a)." -ForegroundColor Red
				Show-ServerTestUsage
				exit 2
			}
			default {
				Write-Host "ERROR: unknown profile '$($Argv[0])'." -ForegroundColor Red
				Show-ServerTestUsage
				exit 2
			}
		}
	}
	if ($Argv.Count -eq 2 -and $Argv[0].ToLowerInvariant() -eq "slice") {
		$id = $Argv[1].ToLowerInvariant()
		if (-not $Script:SliceTests.ContainsKey($id)) {
			Write-Host "ERROR: unknown slice id '$id'. Supported: $($Script:SupportedSlices -join ', ')" -ForegroundColor Red
			exit 2
		}
		return @{ Name = "slice"; SliceId = $id; Paths = $Script:SliceTests[$id] }
	}

	Write-Host "ERROR: invalid arguments." -ForegroundColor Red
	Show-ServerTestUsage
	exit 2
}

if (-not (Test-Path -LiteralPath $ServerDir)) {
	Write-Host "Server folder not found: $ServerDir" -ForegroundColor Red
	exit 2
}

$resolved = Resolve-ServerProfile -Argv $args
$profileName = $resolved.Name
if ($resolved.SliceId) {
	$profileLabel = "slice $($resolved.SliceId)"
} else {
	$profileLabel = $profileName
}

Write-Host "=== Empire of Minds server tests - profile: $profileLabel ===" -ForegroundColor Cyan

if ($profileName -eq "presentation") {
	Write-Host "presentation profile is Godot-only. Use: .\scripts\run-godot-tests.ps1 presentation"
	exit 0
}

$pytest = Get-Command pytest -ErrorAction SilentlyContinue
if (-not $pytest) {
	Write-Host "ERROR: pytest not found on PATH. Install server deps: cd server; pip install -r requirements.txt" -ForegroundColor Red
	exit 2
}

Push-Location $ServerDir
try {
	if ($null -eq $resolved.Paths) {
		Write-Host "Running: pytest -q (all tests under tests/)" -ForegroundColor DarkGray
		& pytest -q
	} else {
		Write-Host "Resolved test files ($($resolved.Paths.Count)):" -ForegroundColor DarkGray
		foreach ($p in $resolved.Paths) {
			Write-Host "  $p"
		}
		& pytest -q $resolved.Paths
	}
	$code = $LASTEXITCODE
} finally {
	Pop-Location
}

if ($code -ne 0) {
	Write-Host ""
	Write-Host "Server tests FAILED (profile: $profileLabel, exit $code)" -ForegroundColor Red
	exit $code
}

Write-Host ""
Write-Host "Server tests passed (profile: $profileLabel)." -ForegroundColor Green
exit 0
