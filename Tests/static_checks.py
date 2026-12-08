#!/usr/bin/env python3
"""Portable checks of repo structure; not a Swift/Metal compiler."""
from pathlib import Path
import json
import re
import subprocess
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
src = root / "Sources"
project = root / "Cyberpunk.xcodeproj" / "project.xcproj"
settings = json.loads(re.sub(r",\s*([}\]])", r"\1", project.read_text()))
target = settings["targets"][0]
b = target["build-settings"]
assert target["name"] == "Cyberpunk"
assert target["product"] == "Products/Cyberpunk.saver"
assert b["PRODUCT_NAME"] == "Cyberpunk"
assert b["WRAPPER_EXTENSION"] == "saver"
assert any(item.get("path") == "<PRODUCTS>/Cyberpunk.saver"
           for group in settings["files"] for item in group.get("children", []))
assert b["PRODUCT_BUNDLE_IDENTIFIER"] == "local.ashesandtechnology.screensaver"
assert b["INFOPLIST_KEY_NSPrincipalClass"] == "AshesExperienceView"
assert b["INFOPLIST_KEY_CFBundleDisplayName"] == "Cyberpunk"
assert b["INFOPLIST_KEY_CFBundleName"] == "Cyberpunk"
assert b["MARKETING_VERSION"] == "0.3.0"
scene = (src / "World/WorldGeometry.swift").read_text()
renderer = (src / "Engine/MetalAtmosphere.swift").read_text()
host = (src / "Host/ScreenExperience.swift").read_text()
prefs = (src / "Interface/ExperienceSettings.swift").read_text()
ui = (src / "Interface/ControlDeck.swift").read_text()
shader = (src / "Engine/Atmosphere.metal").read_text()
world = (src / "World/ProceduralMetropolis.swift").read_text()
build = (root / "build.sh").read_text()
ids = {name:int(id_) for name,id_ in re.findall(r"case \.(\w+):\s*return SIMD4\((\d+),", scene)}
assert ids == {"neonStreets":10,"neonSpire":7,"ashfall":8}, ids
assert "@objc(AshesExperienceView)" in host
assert "ProceduralMetropolis(seed:" in renderer and "opaqueShapeCount" in world
assert "realmBackground(g, U.a.y, U.e, U.m.x)" in shader
assert "emberField" in shader
assert "orbitalDocks" not in world
assert "industrialHaze" in shader and "gradeLuma" in shader
assert "kind > 5.5 && kind < 6.5" in shader
assert "NoirArtDirection.projector" in world
art = (src / "World/NoirArtDirection.swift").read_text()
assert "kind: 6" in art and "sodium" in art and "petrol" in art
assert "var realm: Realm = .neonStreets" in prefs
assert 'case neonStreets = "rainyMetropolis"' in scene
assert "static let defaultRainfall = 0.95" in prefs
assert "static let defaultCondensation = 0.35" in prefs
assert "self.world = NeonStreets(" in renderer
assert "streetVertex" in shader and "streetFragment" in shader
assert 'forResource: "Atmosphere"' in renderer
assert "Sources/Engine/Atmosphere.metal" in build
assert "Sources/**/*.swift" in build
assert 'PRODUCT=$(setting PRODUCT_NAME)' in build
assert 'PACKAGE="$PRODUCT.saver"' in build
assert '<key>CFBundleExecutable</key><string>$PRODUCT</string>' in build
assert "NSHostingController" in ui and "@Observable" in prefs and "@Bindable" in ui
assert "Canvas" in ui and "glassEffect" in ui and "#available(macOS 26.0" in ui
assert "notify_post(event)" in prefs and "notify_register_dispatch(ExperienceStore.event" in host
assert "settings.budget == .efficient" in host
assert "accessibilityDisplayShouldReduceMotion" in host
assert renderer.index("guard let drawable") < renderer.index("needsFogInit = false")
assert "inFlight.wait(timeout: .now())" in renderer
assert "textureAllocationFailed" in host
assert renderer.index("guard let newScene") < renderer.index("textureSize = (width, height)")
assert (root / "LICENSE").read_bytes() == (src / "Resources/LICENSE.txt").read_bytes()
assert (root / "NOTICE.md").read_bytes() == (src / "Resources/NOTICE.md").read_bytes()
assert "Mariusz Ostrowski" in (root / "LICENSE").read_text()
plist = re.search(r'<\?xml.*?</plist>', build, re.S).group()
ET.fromstring(plist)
assert all(x not in shader for x in ["trafficInterior", "mirrorHousing", "riverBackground", "photoSample"])
for name in ["RainView.swift","RainRenderer.swift","RainOptions.swift","TokyoWorld.swift","TrafficWorld.swift"]:
    assert not list(src.rglob(name)), name
# Match each Swift pipeline function name against a Metal vertex / fragment declaration.
for fn in re.findall(r'Self.pipeline\(device, library, "(\w+)", "(\w+)"', renderer):
    for name in fn:
        assert re.search(r'\b(?:vertex|fragment)\s+\w+\s+'+name+r'\(', shader), name
assert shader.count("{") == shader.count("}"), "Metal brace balance"
for script in ["build.sh", "Tests/test-macos.sh"]:
    subprocess.run(["zsh", "-n", str(root / script)], check=True)
print("PASS: structure, branding, realm IDs, shader routing, pipeline names, settings, SwiftUI integrations, licence and shell syntax")
