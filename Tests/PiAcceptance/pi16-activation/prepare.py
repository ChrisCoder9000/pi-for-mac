"""Generate the test bridge from the live import functions."""

import sys
from pathlib import Path

work = Path(sys.argv[1])
bridge = Path(__file__).with_name("Stage.in").read_text()
flow = Path("Sources/Cra/UI/Onboarding/ImportFlow.swift").read_text()
views = Path("Sources/Cra/UI/Onboarding/ImportFlowViews.swift").read_text()
review = Path("Sources/Cra/Services/Import/Importers.swift").read_text()
details = views[
    views.index("struct PiExtensionDetails {") : views.index("struct PiImportDetailButton:")
]
assign = review[review.index("    func extensionSources(") : review.index("    func route(_ key:")]
eligibility = flow[flow.index("    func eligible(_ ext:") : flow.index("    var selectedPackages:")]
recovery = flow[flow.index("    private var extensionBatch =") : flow.index("    var importStore:")]
stage = flow[
    flow.index("    private func seedPinnedExtensions(") : flow.index(
        "    /// Restarting is needed for extensions"
    )
]
bridge = (
    bridge.replace("// DETAILS", details)
    .replace("// SOURCES", assign)
    .replace("// RECOVERY", recovery)
    .replace("// FLOW", eligibility + stage)
)
(work / "Stage.swift").write_text(bridge)


def scenario(name):
    return Path(f"Tests/Scenarios/{name}.scenario").read_text()


seed = next(
    line
    for line in scenario("pi-extension-update").splitlines()
    if line.startswith("seed sidebar.json ")
)
worker = scenario("extension-state-kept").split("extension ${FIXTURES}/KeptStateExtension\n", 1)[1]
case = (
    Path(__file__)
    .with_name("Activation.in")
    .read_text()
    .replace("SIDEBAR", seed)
    .replace("WORKER", worker)
)
(work / "Tests/Scenarios").mkdir(parents=True, exist_ok=True)
(work / "Tests/Scenarios/pi-activation.scenario").write_text(case)
