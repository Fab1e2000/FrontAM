#!/usr/bin/env python3
"""Verify FrontAM module boundaries, Showcase independence, and vendored notice paths."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCES = Path("Sources")
FRONTAM_CORE = SOURCES / "FrontAMCore"
FRONTAM_PLAYER = SOURCES / "FrontAMPlayer"
FRONTAM_POPUP = SOURCES / "FrontAMPopup"
FRONTAM_NAVIGATION = SOURCES / "FrontAMNavigation"
FRONTAM_PAGES = SOURCES / "FrontAMPages"
FRONTAM_UMBRELLA = SOURCES / "FrontAM"
SHOWCASE = Path("Examples/FrontAMShowcase/Sources")
SOURCE_EXTENSIONS = {".swift", ".metal", ".m", ".mm", ".c", ".cc", ".cpp", ".cxx", ".h", ".hh", ".hpp", ".hxx", ".s"}

COMPONENT_IMPORTS = {
    "SwiftUI", "UIKit", "Foundation", "Observation", "AVKit", "AVFoundation",
    "MediaPlayer", "MetalKit", "CoreImage", "CoreGraphics", "UniformTypeIdentifiers",
}
SWIFT_IMPORT = re.compile(
    r"(?:^|;)\s*(?:@\w+(?:\([^\n]*?\))?\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?"
    r"import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(\w+)",
    re.MULTILINE,
)
C_IMPORT = re.compile(r'^\s*(?:@import\s+|#\s*(?:import|include)\s+[<"])([\w./+-]+)', re.MULTILINE)
HOST_REFERENCE = re.compile(
    r"(?i:\bnetease\w*\b)|网易云|\b(?:NeoMusic\w*|Nuke(?:UI)?|NowPlayingModel|ReferenceLibrary|"
    r"ReferenceLyricsReader|LyricsReader|LyricsDocument|LocalLibrary\w*|LocalArtworkImages|LocalMusic\w*|"
    r"PlaylistLibrary\w*|LibraryDownloads|PerformanceDiagnostics|NavigationDiagnostics|"
    r"OnlineSongIdentity|CatalogRouteIdentity|DeferredArtworkKey|PlaylistRouteIdentity|"
    r"ArtworkImagePipeline|AppContainer|AppRuntime|AppShell|AppLogger|AppDefaultsKey|AppStoragePaths|"
    r"AccountPage|MusicQualitySettingsPage|HomeMusicIntegration|ArtistMusicIntegration|SearchMusicIntegration)\b"
)
PAGE_PRESENTATION = re.compile(r"\b(?:LibrarySongItem|SearchPageModel|LibraryRoute|LibraryNavigationPreview)\b")
VISUAL_PRESENTATION = re.compile(r"\b(?:LibraryToast\w*|LibraryHaptics|ArtworkLoadAction|ArtworkView)\b")
NAVIGATION_HOST_REFERENCE = re.compile(
    r"\b(?:SearchPageModel|LibraryRoute|LibraryNavigationPreview|AlbumArtworkBackdrop)\b"
)
VENDOR_NOTICES = (
    "Vendor/LNPopupController/NEOMUSIC-PATCHES.md",
    "Vendor/LNPopupUI/NEOMUSIC-PATCHES.md",
)
PATH_REFERENCE = re.compile(
    r"(?:[\w. +()-]+/)+[\w. +()-]+"
    r"|[\w+-]+\.(?:swift|h|m|mm|c|cc|cpp|resolved|md)"
    r"|Sources|Tests|LICENSE|COPYING\.[A-Z]+|UTFCPP-LICENSE"
)


def allowed_imports(relative: Path) -> set[str]:
    if relative.is_relative_to(FRONTAM_CORE):
        return {"Foundation", "SwiftUI", "UIKit", "Observation", "CoreImage", "CoreGraphics", "ImageIO"}
    if relative.is_relative_to(FRONTAM_PLAYER):
        imports = COMPONENT_IMPORTS | {"FrontAMCore", "MelismaControls"}
        if relative == FRONTAM_PLAYER / "NowPlaying/NowPlayingAirPlayButton.swift":
            imports |= {"CoreBluetooth"}
        return imports
    if relative.is_relative_to(FRONTAM_POPUP):
        return {"Foundation", "SwiftUI", "UIKit", "FrontAMCore", "FrontAMPlayer", "LNPopupUI", "MelismaControls"}
    if relative.is_relative_to(FRONTAM_NAVIGATION):
        return {"Foundation", "SwiftUI", "UIKit", "FrontAMCore"}
    if relative.is_relative_to(FRONTAM_PAGES):
        imports = {
            "Foundation", "SwiftUI", "UIKit", "Observation", "CoreImage", "CoreGraphics",
            "PhotosUI", "UniformTypeIdentifiers", "FrontAMCore", "FrontAMNavigation",
        }
        if relative == FRONTAM_PAGES / "Home/HomeRibbonBackdrop.swift":
            imports |= {"Metal", "MetalKit"}
        return imports
    if relative.is_relative_to(FRONTAM_UMBRELLA):
        return {"FrontAMCore", "FrontAMPlayer", "FrontAMPopup", "FrontAMNavigation", "FrontAMPages"}
    return set()


def check_source(relative: Path, text: str) -> list[str]:
    errors = []
    in_package = relative.is_relative_to(SOURCES)
    in_player = relative.is_relative_to(FRONTAM_PLAYER)
    in_showcase = relative.is_relative_to(SHOWCASE)
    package_imports = allowed_imports(relative) if in_package else set()

    shader = relative.suffix == ".metal" and (in_player or relative in {
        FRONTAM_PAGES / "Resources/HomeSilk.metal",
        FRONTAM_PAGES / "Resources/RoamingFan.metal",
    })
    if relative.suffix == ".metal" and not shader:
        errors.append("unexpected shader outside FrontAMPlayer and approved home effects")

    if relative.suffix == ".swift":
        for module in SWIFT_IMPORT.findall(text):
            allowed = module in ({"FrontAM", "Foundation", "Observation", "SwiftUI", "UIKit"} if in_showcase else package_imports)
            if not allowed:
                errors.append(f"import {module} is outside this source's dependency boundary")

    if in_showcase:
        if relative.suffix != ".swift":
            errors.append("FrontAMShowcase app sources must be Swift")
        if HOST_REFERENCE.search(text):
            errors.append("FrontAMShowcase must use independent demo data")

    if in_package:
        if not package_imports:
            errors.append("FrontAM source must belong to a declared module")
        if relative.suffix != ".swift":
            native_headers = {
                module for module in package_imports if not module.startswith("FrontAM")
            } - {"LNPopupUI", "MelismaControls"}
            if shader:
                native_headers.add("metal_stdlib")
            for header in C_IMPORT.findall(text):
                if header.split("/", 1)[0].split(".", 1)[0] not in native_headers:
                    errors.append(f"import {header} is outside this source's dependency boundary")
        if HOST_REFERENCE.search(text):
            errors.append("FrontAM presentation must consume host interfaces")
        if not relative.is_relative_to(FRONTAM_PAGES) and PAGE_PRESENTATION.search(text):
            errors.append("Page models belong in FrontAMPages")
        if not (relative.is_relative_to(FRONTAM_CORE) or relative.is_relative_to(FRONTAM_PAGES)) and VISUAL_PRESENTATION.search(text):
            errors.append("Shared page visuals belong in FrontAMCore and FrontAMPages")
        if relative.is_relative_to(FRONTAM_NAVIGATION) and NAVIGATION_HOST_REFERENCE.search(text):
            errors.append("FrontAMNavigation must use host-supplied routes, chrome and content")
        if not relative.is_relative_to(FRONTAM_POPUP) and re.search(r"\bLNPopup\w*\b", text):
            errors.append("LNPopup integration belongs in FrontAMPopup")
        if re.search(
            r'\bBundle\s*\.\s*main\b|\[\s*NSBundle\s+mainBundle\b|\bUIImage\s*\(\s*named\s*:|"(?:netease[-:]|catalog:|catalog-guest:|home:playlist:|preview\.appearance)',
            text,
        ):
            errors.append("FrontAM resources and identities must be independent of the app bundle and account format")
    return [f"{relative}: {error}" for error in errors]


def check_vendor_notices() -> list[str]:
    errors = []
    for name in VENDOR_NOTICES:
        notice = ROOT / name
        if not notice.exists():
            errors.append(f"{name}: missing notice file")
            continue
        has_refs = False
        for line_no, line in enumerate(notice.read_text(encoding="utf-8").splitlines(), start=1):
            for ref in re.findall(r"`([^`]+)`", line):
                if not PATH_REFERENCE.fullmatch(ref):
                    continue
                has_refs = True
                resolved = (notice.parent / ref).resolve()
                if not resolved.is_relative_to(ROOT) or not resolved.exists():
                    errors.append(f"{name}:{line_no}: invalid local path {ref}")
        if not has_refs:
            errors.append(f"{name}: no local paths documented")
    return errors


def main() -> int:
    sources = sorted(
        path
        for directory in (SOURCES, SHOWCASE)
        for path in (ROOT / directory).rglob("*")
        if path.is_file() and path.suffix.lower() in SOURCE_EXTENSIONS
    )
    errors = [error for source in sources for error in check_source(source.relative_to(ROOT), source.read_text())]
    for directory in (FRONTAM_CORE, FRONTAM_PLAYER, FRONTAM_POPUP, FRONTAM_NAVIGATION, FRONTAM_PAGES, FRONTAM_UMBRELLA, SHOWCASE):
        if not any(source.is_relative_to(ROOT / directory) for source in sources):
            errors.append(f"No sources found in {directory}")
    errors.extend(check_vendor_notices())
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"FrontAM boundaries and vendor notices passed ({len(sources)} source files).")
    return 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        import unittest

        class HostBoundaryTests(unittest.TestCase):
            def test_host_types_are_rejected_in_package_and_showcase(self):
                for path in [FRONTAM_CORE / "Model.swift", SHOWCASE / "Model.swift"]:
                    for text in ["let client: NeteaseMusicClient", "let client: NeoMusicService"]:
                        self.assertTrue(check_source(path, text), (path, text))
                    self.assertEqual(check_source(path, "struct DisplayTitle {}"), [])

        unittest.main(argv=[sys.argv[0]])
    else:
        sys.exit(main())
