"""The world pipeline's command line (world contract §11.2):

    python -m ironroad_world build <spec.json>
    python -m ironroad_world validate <region.json>
    python -m ironroad_world verify [root]
    python -m ironroad_world compose <region.json> <leg_id> <s_mm> <weather> <light> [node_state.json]
        [--gates gates.json] [--out vista.json] [--manifest manifest.json] [--preview preview.png]

`build` generates, validates, writes the region document and its manifest,
and (unless `--no-preview`) a chart preview PNG, per the region spec's own
`outputs` block (§11.2's region spec schema). `validate` runs the full §12
suite this reference can check from a document alone (`validate.run`) on any
region document, hand-authored included. `verify` recomputes every manifest
under `design/assets/world` (or a given root) and fails on any mismatch. `compose`
is `compose(region, leg_id, s_mm, weather, light, node_state, gates) -> vista
document`; the contract's own line names no output path, so writing the
result anywhere beyond stdout is this module's own addition, gated behind
`--out`/`--manifest`/`--preview` flags (documented here as an elaboration,
not a contract requirement).

Every command exits `0` on success, `1` if any conformance check failed or
the command's input was invalid, printing one line per `Finding` (id,
ok/FAIL, measured, threshold, message) so a builder can act on it without
reading the contract.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import contract
from . import manifest as manifest_mod
from . import preview as preview_mod
from . import validate as validate_mod
from .composer import compose as compose_fn
from .document import committed_json
from .generate import GenerationError, generate
from .graph import leg_by_id

__all__ = ["main"]


def _print_findings(findings: list[validate_mod.Finding]) -> bool:
    ok = True
    for f in findings:
        status = "ok" if f.ok else "FAIL"
        print(f"[{status}] {f.id}: {f.message} (measured={f.measured!r} threshold={f.threshold!r})")
        if not f.ok:
            ok = False
    return ok


def _repo_root() -> Path:
    return manifest_mod.REPO_ROOT


def _resolve(path_str: str) -> Path:
    """A spec's `outputs` paths are repository-relative POSIX paths
    (§11.5); resolve them against the repository root regardless of the
    caller's own current directory.
    """
    p = Path(path_str)
    return p if p.is_absolute() else _repo_root() / path_str


def cmd_build(args: argparse.Namespace) -> int:
    spec_path = Path(args.spec)
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    if spec.get("kind") != "region":
        print(f"build: spec {spec_path} has kind {spec.get('kind')!r}, expected 'region'", file=sys.stderr)
        return 1

    seed_int = int(spec["seed"], 16)
    levels = spec["levels"]
    overrides = dict(spec.get("params", {}))
    # The spec's contract is the one its generator stamps (§10).
    version = next((g for g, c in contract.GENERATOR_CONTRACTS.items() if c == spec["contract"]), None)
    if version is None:
        print(f"build: spec {spec_path} has contract {spec['contract']!r}, which no generator here makes", file=sys.stderr)
        return 1
    params = contract.PARAMS_BY_GENERATOR[version](**overrides)

    try:
        region = generate(seed_int, levels, params, version)
    except GenerationError as exc:
        print(f"build: generation failed for {spec_path}:\n{exc}", file=sys.stderr)
        return 1

    doc = validate_mod.region_to_dict(region)
    findings = validate_mod.run(doc)
    ok = all(f.ok for f in findings)
    if not args.quiet:
        _print_findings(findings)
    if not ok:
        print(f"build: {spec_path} failed conformance", file=sys.stderr)
        return 1

    outputs = spec["outputs"]
    region_path = _resolve(outputs["region"])
    region_path.parent.mkdir(parents=True, exist_ok=True)
    region_path.write_text(committed_json(doc), encoding="utf-8")

    preview_paths: list[Path] = []
    if "preview" in outputs and not args.no_preview:
        preview_path = _resolve(outputs["preview"])
        preview_path.parent.mkdir(parents=True, exist_ok=True)
        preview_path.write_bytes(preview_mod.chart_png(region))
        preview_paths.append(preview_path)

    manifest_path = _resolve(outputs["manifest"])
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    conformance = _conformance(findings)
    man = manifest_mod.build_manifest(
        kind="region",
        contract_version=doc["contract"],
        spec_path=spec_path,
        output_paths=[region_path],
        preview_paths=preview_paths,
        conformance=conformance,
    )
    manifest_mod.write_manifest(man, manifest_path)

    print(f"build: wrote {region_path}, {manifest_path}" + (f", {preview_paths[0]}" if preview_paths else ""))
    return 0


def cmd_validate(args: argparse.Namespace) -> int:
    doc = json.loads(Path(args.region).read_text(encoding="utf-8"))
    findings = validate_mod.run(doc)
    ok = _print_findings(findings)
    return 0 if ok else 1


def cmd_verify(args: argparse.Namespace) -> int:
    root = args.root if args.root else None
    findings = manifest_mod.verify_all(root)
    if not findings:
        print(f"verify: no manifests found under {root or (manifest_mod.REPO_ROOT / 'design' / 'assets' / 'world')}")
        return 0
    ok = _print_findings(findings)
    return 0 if ok else 1


def cmd_compose(args: argparse.Namespace) -> int:
    region_path = Path(args.region)
    doc = json.loads(region_path.read_text(encoding="utf-8"))
    region = validate_mod.region_from_dict(doc)

    node_state = json.loads(Path(args.node_state).read_text(encoding="utf-8")) if args.node_state else None
    gates = json.loads(Path(args.gates).read_text(encoding="utf-8")) if args.gates else {}

    try:
        leg_by_id(region, args.leg_id)
    except KeyError:
        print(f"compose: no leg {args.leg_id!r} in {region_path}", file=sys.stderr)
        return 1

    vista = compose_fn(region, args.leg_id, args.s_mm, args.weather, args.light, node_state, gates)
    findings = validate_mod.validate_vista(vista, region=region)
    findings.extend(validate_mod.check_copy(vista))
    ok = all(f.ok for f in findings)
    if not args.quiet:
        _print_findings(findings)

    if args.out:
        out_path = _resolve(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(committed_json(vista), encoding="utf-8")
        outputs = [out_path]
        preview_paths: list[Path] = []
        if args.preview:
            preview_path = _resolve(args.preview)
            preview_path.parent.mkdir(parents=True, exist_ok=True)
            preview_path.write_bytes(preview_mod.vista_png(vista))
            preview_paths.append(preview_path)
        if args.manifest:
            manifest_path = _resolve(args.manifest)
            manifest_path.parent.mkdir(parents=True, exist_ok=True)
            conformance = _conformance(findings)
            man = manifest_mod.build_manifest(
                kind="vista",
                contract_version=vista["contract"],
                spec_path=region_path,
                output_paths=outputs,
                preview_paths=preview_paths,
                conformance=conformance,
            )
            manifest_mod.write_manifest(man, manifest_path)
        print(f"compose: wrote {out_path}" + (f", {args.manifest}" if args.manifest else ""))
    else:
        print(committed_json(vista))

    return 0 if ok else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="python -m ironroad_world")
    sub = parser.add_subparsers(dest="command", required=True)

    p_build = sub.add_parser("build", help="generate + validate + preview + manifest a region spec")
    p_build.add_argument("spec")
    p_build.add_argument("--quiet", action="store_true")
    p_build.add_argument("--no-preview", action="store_true")
    p_build.set_defaults(func=cmd_build)

    p_validate = sub.add_parser("validate", help="run the §12 suite on any region document")
    p_validate.add_argument("region")
    p_validate.set_defaults(func=cmd_validate)

    p_verify = sub.add_parser("verify", help="recompute every manifest under design/assets/world (or a given root)")
    p_verify.add_argument("root", nargs="?")
    p_verify.set_defaults(func=cmd_verify)

    p_compose = sub.add_parser("compose", help="compose one vista from a region document")
    p_compose.add_argument("region")
    p_compose.add_argument("leg_id")
    p_compose.add_argument("s_mm", type=int)
    p_compose.add_argument("weather")
    p_compose.add_argument("light")
    p_compose.add_argument("node_state", nargs="?", default=None, help="path to a node_state JSON file")
    p_compose.add_argument("--gates", default=None, help="path to a gates JSON file")
    p_compose.add_argument("--out", default=None, help="write the vista document here")
    p_compose.add_argument("--manifest", default=None, help="write a manifest here (requires --out)")
    p_compose.add_argument("--preview", default=None, help="write a top-down PNG here (requires --out)")
    p_compose.add_argument("--quiet", action="store_true")
    p_compose.set_defaults(func=cmd_compose)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())


def _conformance(findings) -> dict:
    """One verdict per §12 id: "pass" only if EVERY finding under that id
    passed. A later "not checked" pass must never mask an earlier failure
    (the manifest records the recorded pass that T-MAN-01 trusts).
    """
    verdict: dict[str, str] = {}
    for f in findings:
        prior = verdict.get(f.id, "pass")
        verdict[f.id] = "pass" if (prior == "pass" and f.ok) else "fail"
    return dict(sorted(verdict.items()))
