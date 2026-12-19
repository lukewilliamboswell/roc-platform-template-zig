# Development environment and tasks for the Zig platform template, realised by roc-blueprint.
#
#     blueprint run check              # pins, policy, the scripts' tests and formatting
#     blueprint run fetch-link-inputs  # the locked linker inputs, before building from a fresh checkout
#     blueprint run test               # build the host, then check, build and run every example
#     blueprint run release-test -- test-examples --update   # record what the examples print in tests/spec.json
#     blueprint run bundle             # the platform bundle, in the repository root
#     blueprint run release-package -- build VERSION --platform-bundle DIR
#     blueprint run link-inputs        # build the linker-input release candidate (Linux)
#     blueprint shell                  # the development environment
#     blueprint update                 # refresh Blueprint.lock
#
# One Roc release, named by `roc_version`, builds and tests everything here.
# The tasks run it as `roc-stable` for the scripts and as `roc` for the platform
# and its examples. Nothing here uses a nightly: nightly.yml separately tests
# the latest published platform with the latest one.
app [config] { pf: platform "https://github.com/lukewilliamboswell/roc-blueprint/releases/download/0.15.0/5giAmGTfXJEHeG1gewGLv1fCGsF8cWowLJLkk7qij9di.tar.zst" }

import pf.Recipes

roc_version = "0.1.0"

config = [
	Name("roc-platform-template-zig"),
	Systems(["x86_64-linux", "aarch64-linux", "aarch64-darwin", "x86_64-darwin", "x86_64-windows"]),
	Environment(
		"scripts",
		[
			Programs([Fetch("roc-stable", Recipes.roc_release(roc_version))]),
			# Every bundle the scripts depend on, including dependencies of
			# dependencies: `roc-stable deps scripts/check_all.roc` lists them.
			RocPackages([
				"https://github.com/roc-lang/http/releases/download/1.0.0/6ZUwqYhCS8PU9Mo6MF7oV82ET2o7KYb57CLKDq4cq4sS.tar.zst",
				"https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
			]),
			Expect(["git"]),
		],
	),
	Environment("roc", [Programs([Fetch("roc", Recipes.roc_release(roc_version))])]),
	Environment(
		"dev",
		[
			Extend("scripts"),
			# The exact Zig release that builds the host; build.zig.zon and
			# runtime/sources.json name the same version. The Zig-listed mirror
			# serves the same checksum-locked archives as ziglang.org.
			Programs([
				Fetch("roc", Recipes.roc_release(roc_version)),
				Fetch(
					"zig",
					|system| match system {
						"x86_64-linux" => Mirrored(Archive("https://pkg.hexops.org/zig/zig-x86_64-linux-0.17.0.tar.xz", TarXz, "zig-x86_64-linux-0.17.0/zig"), ["https://ziglang.org/download/0.17.0/zig-x86_64-linux-0.17.0.tar.xz"])
						"aarch64-linux" => Mirrored(Archive("https://pkg.hexops.org/zig/zig-aarch64-linux-0.17.0.tar.xz", TarXz, "zig-aarch64-linux-0.17.0/zig"), ["https://ziglang.org/download/0.17.0/zig-aarch64-linux-0.17.0.tar.xz"])
						"aarch64-darwin" => Mirrored(Archive("https://pkg.hexops.org/zig/zig-aarch64-macos-0.17.0.tar.xz", TarXz, "zig-aarch64-macos-0.17.0/zig"), ["https://ziglang.org/download/0.17.0/zig-aarch64-macos-0.17.0.tar.xz"])
						"x86_64-darwin" => Mirrored(Archive("https://pkg.hexops.org/zig/zig-x86_64-macos-0.17.0.tar.xz", TarXz, "zig-x86_64-macos-0.17.0/zig"), ["https://ziglang.org/download/0.17.0/zig-x86_64-macos-0.17.0.tar.xz"])
						"x86_64-windows" => Mirrored(Archive("https://pkg.hexops.org/zig/zig-x86_64-windows-0.17.0.zip", Zip, "zig-x86_64-windows-0.17.0/zig.exe"), ["https://ziglang.org/download/0.17.0/zig-x86_64-windows-0.17.0.zip"])
						_ => Unavailable
					},
				),
			]),
			Expect(["sha256sum", "tar", "gzip", "zip", "unzip", "gh"]),
		],
	),
	Environment(
		"docs",
		[
			Extend("roc"),
			Programs([
				Fetch(
					"roc-docs",
					|system| match system {
						"x86_64-darwin" | "x86_64-windows" => Unavailable
						_ => Recipes.file("https://github.com/lukewilliamboswell/roc-automation/releases/download/tools-0.14.0/roc-docs-{system}")(system)
					},
				),
			]),
		],
	),
	# Compare the committed host bindings with what `roc` generates.
	Task("glue", [Use("dev"), Run(["roc-stable", "scripts/check_glue.roc"])]),
	Task("docs", [Use("docs"), Run(["roc-docs", "build", "--workspace", ".", "--pdf-filename", "roc-platform-template-zig.pdf", "--site-url", "https://lukewilliamboswell.github.io/roc-platform-template-zig/", "--api-entrypoint", "platform/main.roc"])]),
	Task("docs-manual", [Use("docs"), Run(["roc-docs", "build", "--workspace", ".", "--pdf-filename", "roc-platform-template-zig.pdf", "--site-url", "https://lukewilliamboswell.github.io/roc-platform-template-zig/"])]),
	Shell("default", [Use("dev")]),
	Task("check", [Use("dev"), Run(["roc-stable", "scripts/check_all.roc"])]),
	Task("pins", [Use("scripts"), Run(["roc-stable", "scripts/check_no_pins.roc"])]),
	# The locked linker inputs, downloaded once and verified on every use.
	Task("fetch-link-inputs", [Use("dev"), Run(["zig", "build", "fetch-link-inputs"])]),
	# The host as a release ships it.
	Task("build-release", [Use("dev"), Run(["zig", "build", "-Doptimize=ReleaseSafe"])]),
	Task("test", [Use("dev"), Run(["zig", "build", "test"])]),
	Task("bundle", [Use("dev"), Run(["roc-stable", "scripts/bundle.roc"])]),
	Environment("release-test", [Extend("roc"), Programs([Fetch("release-package", release_package)])]),
	Environment("release", [Extend("dev"), Programs([Fetch("release-package", release_package)])]),
	Task("release-package", [Use("release"), Run(["release-package"])]),
	Task("release-test", [Use("release-test"), Run(["release-package"])]),
	# OpenBSD has no runner, so its link is all that CI checks.
	Task("link-openbsd", [Use("release-test"), Run(["roc", "build", "--target=x64openbsd", "--output=.zig-cache/hello-openbsd", "examples/hello_world/main.roc"])]),
	Task("sbom", [Use("dev"), Run(["roc-stable", "scripts/sbom.roc"])]),
	Task("test-expects", [Use("dev"), Run(["roc-stable", "scripts/test_expects.roc"])]),
	Task("test-host", [Use("dev"), Run(["zig", "build", "test-host", "-Doptimize=ReleaseSafe"])]),
	Task("link-inputs", [Use("scripts"), Run(["roc-stable", "scripts/build_link_inputs.roc"])]),
	# The tooling compiler, as release notes record it.
	Task("compiler-version", [Use("scripts"), Run(["roc-stable", "version"])]),
	Task("json-value-tests", [Use("scripts"), Run(["roc-stable", "test", "scripts/src/JsonValue.roc"])]),
	Task("link-input-tests", [Use("scripts"), Run(["roc-stable", "test", "scripts/src/LinkInputs.roc"])]),
]

release_package = Recipes.file("https://github.com/lukewilliamboswell/roc-automation/releases/download/tools-0.14.0/release-package-{system}")
