"""Writes the generated fixtures deterministically into the fixtures folder: large.yaml, 50 workflows of 20 steps each,
with comments, hooks and conditions, and the malformed deep-nesting.yaml and huge-scalar.yaml.

Usage: python generate_fixtures.py <fixtures-folder>
"""
import pathlib
import sys

lines = [
    "# A large configuration, generated for the probe's measurements.",
    "schemaVersion: 1",
    "",
    "project:",
    "  name: example-large",
    "",
    "engine:",
    "  version: 2.0.0",
    "",
    "workflows:",
]
for workflow in range(1, 51):
    lines += [f"  # Workflow {workflow}.", f"  flow-{workflow:02}:", f"    description: The generated workflow number {workflow}.", "    hooks:", "      before:", f"        - uses: example.prepare-{workflow}", "      finally:", "        - uses: example.cleanup", "    steps:"]
    for step in range(1, 21):
        lines += [f"      step-{step:02}:", f"        uses: example.task-{(workflow * 20 + step) % 37}"]
        if step > 1:
            lines.append(f"        needs: [step-{step - 1:02}]" if step % 2 else f"        needs: step-{step - 1:02}")
        lines += ["        with:", f"          configuration: Release", f"          retries: {step % 4}", f"          verbose: {'true' if step % 3 == 0 else 'false'}", f"          label: \"step {step} of flow {workflow}\""]
        if step % 5 == 0:
            lines += ["        when:", "          all:", "            - publishesPackages", "            - not: releaseIsStable"]
        if step % 7 == 0:
            lines += ["        hooks:", "          onFailure:", "            - uses: example.collect-diagnostics"]
        if step % 10 == 0:
            lines.append("        # A step that runs once its predecessor passes.")
folder = pathlib.Path(sys.argv[1])
(folder / "large.yaml").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
deep = ["schemaVersion: 1", "project:", "  name: example", "engine:", "  version: 2.0.0", "workflows:", "  deep:", "    steps:", "      nested:", "        with:"]
deep += ["  " * (5 + level) + f"level-{level}:" for level in range(1, 201)] + ["  " * 206 + "value: end"]
(folder / "malformed" / "deep-nesting.yaml").write_text("\n".join(deep) + "\n", encoding="utf-8", newline="\n")
huge = ["schemaVersion: 1", "project:", "  name: example", "engine:", "  version: 2.0.0", "workflows:", "  huge:", "    description: " + "example " * 262144]
(folder / "malformed" / "huge-scalar.yaml").write_text("\n".join(huge) + "\n", encoding="utf-8", newline="\n")
