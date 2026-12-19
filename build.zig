const std = @import("std");
const builtin = @import("builtin");

/// Roc target definitions matching src/cli/target.zig
const RocTarget = enum {
    // x64 (x86_64) targets
    x64mac,
    x64win,
    x64musl,
    x64v1musl,
    x64openbsd,
    x64v1openbsd,

    // arm64 (aarch64) targets
    arm64mac,
    arm64musl,
    arm64v1musl,

    fn toZigTarget(self: RocTarget) std.Target.Query {
        return switch (self) {
            .x64mac => .{ .cpu_arch = .x86_64, .os_tag = .macos },
            .x64win => .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .msvc },
            .x64musl => .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
            .x64v1musl => .{
                .cpu_arch = .x86_64,
                .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64 },
                .os_tag = .linux,
                .abi = .musl,
            },
            .x64openbsd => .{ .cpu_arch = .x86_64, .os_tag = .openbsd },
            .x64v1openbsd => .{
                .cpu_arch = .x86_64,
                .cpu_model = .{ .explicit = &std.Target.x86.cpu.x86_64 },
                .os_tag = .openbsd,
            },
            .arm64mac => .{ .cpu_arch = .aarch64, .os_tag = .macos },
            .arm64musl => .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl },
            .arm64v1musl => .{
                .cpu_arch = .aarch64,
                .cpu_model = .{ .explicit = &std.Target.aarch64.cpu.generic },
                .os_tag = .linux,
                .abi = .musl,
            },
        };
    }

    fn targetDir(self: RocTarget) []const u8 {
        return switch (self) {
            .x64mac => "x64mac",
            .x64win => "x64win",
            .x64musl => "x64musl",
            .x64v1musl => "x64v1musl",
            .x64openbsd => "x64openbsd",
            .x64v1openbsd => "x64v1openbsd",
            .arm64mac => "arm64mac",
            .arm64musl => "arm64musl",
            .arm64v1musl => "arm64v1musl",
        };
    }

    fn libFilename(self: RocTarget) []const u8 {
        return switch (self) {
            .x64win => "host.lib",
            else => "libhost.a",
        };
    }

    fn baselineMuslTarget(self: RocTarget) ?RocTarget {
        return switch (self) {
            .x64musl => .x64v1musl,
            .arm64musl => .arm64v1musl,
            else => null,
        };
    }
};

/// All cross-compilation targets for `zig build`
const all_targets = [_]RocTarget{
    .x64mac,
    .x64win,
    .x64musl,
    .x64v1musl,
    .x64openbsd,
    .x64v1openbsd,
    .arm64mac,
    .arm64musl,
    .arm64v1musl,
};

pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{});

    // The linker-input tool runs on the build host, so `zig build` needs no Python.
    const link_inputs = b.addExecutable(.{
        .name = "link_inputs",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/link_inputs.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    const runtime_stage = linkInputsRun(b, link_inputs, "stage");

    const fetch_step = b.step("fetch-link-inputs", "Download and verify the locked linker inputs");
    fetch_step.dependOn(&linkInputsRun(b, link_inputs, "fetch").step);
    const check_step = b.step("check-link-inputs", "Verify the cached linker inputs match the lock");
    check_step.dependOn(&linkInputsRun(b, link_inputs, "check").step);

    // Default step: build for all targets
    const all_step = b.getInstallStep();

    // Create copy step for all targets
    const copy_all = b.addUpdateSourceFiles();
    all_step.dependOn(&copy_all.step);
    copy_all.step.dependOn(&runtime_stage.step);

    // Build for each Roc target
    for (all_targets) |roc_target| {
        const target = b.resolveTargetQuery(roc_target.toZigTarget());
        const host_lib = buildHostLib(b, target, optimize);

        // Copy to platform/targets/{target}/libhost.a (or host.lib for Windows)
        copy_all.addCopyFileToSource(
            host_lib.getEmittedBin(),
            b.pathJoin(&.{ "platform", "targets", roc_target.targetDir(), roc_target.libFilename() }),
        );

        // OpenBSD links a startup object and libc stubs built here, not locked inputs.
        if (target.result.os.tag == .openbsd) {
            const dir = b.pathJoin(&.{ "platform", "targets", roc_target.targetDir() });
            copy_all.addCopyFileToSource(openBsdStartup(b, target), b.pathJoin(&.{ dir, "crt0.o" }));
            copy_all.addCopyFileToSource(openBsdStub(b, target, "c", "src/openbsd_libc_stub.zig"), b.pathJoin(&.{ dir, "libc.so" }));
            copy_all.addCopyFileToSource(openBsdStub(b, target, "pthread", "src/openbsd_libpthread_stub.zig"), b.pathJoin(&.{ dir, "libpthread.so" }));
        }
    }

    // Native step: build only for the current platform
    const native_step = b.step("native", "Build host library for native platform only");

    const native_target = b.standardTargetOptions(.{});

    // Detect native RocTarget and copy to proper targets folder
    const native_roc_target = detectNativeRocTarget(native_target.result) orelse {
        std.debug.print("Unsupported native platform\n", .{});
        return;
    };

    const native_lib = buildHostLib(b, b.resolveTargetQuery(native_roc_target.toZigTarget()), optimize);
    b.installArtifact(native_lib);

    const copy_native = b.addUpdateSourceFiles();
    copy_native.addCopyFileToSource(
        native_lib.getEmittedBin(),
        b.pathJoin(&.{ "platform", "targets", native_roc_target.targetDir(), native_roc_target.libFilename() }),
    );
    // Every target links against its staged linker inputs, not only musl.
    copy_native.step.dependOn(&runtime_stage.step);

    if (native_roc_target.baselineMuslTarget()) |baseline_roc_target| {
        const baseline_lib = buildHostLib(b, b.resolveTargetQuery(baseline_roc_target.toZigTarget()), optimize);
        copy_native.addCopyFileToSource(
            baseline_lib.getEmittedBin(),
            b.pathJoin(&.{ "platform", "targets", baseline_roc_target.targetDir(), baseline_roc_target.libFilename() }),
        );
        native_step.dependOn(&baseline_lib.step);
    }
    native_step.dependOn(&copy_native.step);
    native_step.dependOn(&native_lib.step);

    // Docs step: verify Roc docs generation for the platform API.
    const docs_step = b.step("docs", "Generate Roc platform API docs");
    const docs = b.addSystemCommand(&.{
        "roc",
        "docs",
        "platform/main.roc",
        "--output=.zig-cache/roc-docs",
        "--no-cache",
    });
    docs_step.dependOn(&docs.step);

    // Test step: run unit tests and integration tests
    const test_step = b.step("test", "Run all tests (unit tests and integration tests)");
    test_step.dependOn(&docs.step);

    // Unit tests for platform code
    const host_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/host.zig"),
            .target = native_target,
            .optimize = optimize,
        }),
    });

    const run_host_tests = b.addRunArtifact(host_tests);
    b.step("test-host", "Run host unit tests").dependOn(&run_host_tests.step);

    // Shared examples runner against tests/spec.json and the native host.
    const run_integration = b.addSystemCommand(&.{
        "blueprint",
        "run",
        "release-test",
        "--",
        "test-examples",
    });
    // Integration tests need the native platform library to be built first
    run_integration.step.dependOn(&copy_native.step);
    // Run integration after unit tests
    run_integration.step.dependOn(&run_host_tests.step);

    test_step.dependOn(&run_integration.step);
}

/// Run the linker-input tool from the repository root; it reads and writes the source tree.
fn linkInputsRun(b: *std.Build, tool: *std.Build.Step.Compile, command: []const u8) *std.Build.Step.Run {
    const run = b.addRunArtifact(tool);
    run.setCwd(b.path("."));
    run.addArg(command);
    run.has_side_effects = true;
    return run;
}

/// Detect which RocTarget matches the native platform
fn detectNativeRocTarget(target: std.Target) ?RocTarget {
    return switch (target.os.tag) {
        .macos => switch (target.cpu.arch) {
            .x86_64 => .x64mac,
            .aarch64 => .arm64mac,
            else => null,
        },
        .linux => switch (target.cpu.arch) {
            .x86_64 => .x64musl,
            .aarch64 => .arm64musl,
            else => null,
        },
        .windows => switch (target.cpu.arch) {
            .x86_64 => .x64win,
            .aarch64 => null,
            else => null,
        },
        else => null,
    };
}

fn buildHostLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Step.Compile {
    const host_lib = b.addLibrary(.{
        .name = "host",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/host.zig"),
            .target = target,
            .optimize = optimize,
            .strip = optimize != .debug,
            .pic = true,
        }),
    });
    // Linux gets compiler-rt from the verified runtime; other targets embed it.
    host_lib.bundle_compiler_rt = target.result.os.tag != .linux;

    return host_lib;
}

/// The `crt0.o` an OpenBSD executable starts from: `_start` and the
/// `.note.openbsd.ident` the kernel requires, compiled from the OpenBSD
/// sources Zig ships.
fn openBsdStartup(b: *std.Build, target: std.Build.ResolvedTarget) std.Build.LazyPath {
    const obj = b.addObject(.{
        .name = "crt0",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = .small,
            .strip = true,
            .pic = true,
            // For the OpenBSD libc headers the sources include.
            .link_libc = true,
            .stack_protector = false,
        }),
    });
    const csu = std.Build.LazyPath.zig_lib.path(b, "libc/openbsd/lib/csu");
    for ([_][]const u8{ "crt0.c", "crtbegin.c" }) |file| {
        obj.root_module.addCSourceFile(.{ .file = csu.path(b, file), .flags = &.{"-w"} });
    }
    obj.root_module.addIncludePath(csu);
    obj.root_module.addIncludePath(csu.path(b, "amd64"));
    return obj.getEmittedBin();
}

/// A link-time stand-in for an OpenBSD system library. Its unversioned soname,
/// `lib<name>.so`, makes ld.so load whichever version is installed.
fn openBsdStub(b: *std.Build, target: std.Build.ResolvedTarget, name: []const u8, source: []const u8) std.Build.LazyPath {
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .dynamic,
        .root_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = .small,
            .strip = true,
            .pic = true,
            .single_threaded = true,
        }),
    });
    return lib.getEmittedBin();
}
