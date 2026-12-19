//! Link-time stand-in for OpenBSD's libpthread.so; see openbsd_libc_stub.zig.
//!
//! Only names in OpenBSD's lib/librthread/Symbols.map belong here. Mutexes and
//! thread-specific data are in libc.

fn stub() callconv(.c) void {}

comptime {
    for ([_][]const u8{
        "pthread_attr_destroy",
        "pthread_attr_init",
        "pthread_attr_setguardsize",
        "pthread_attr_setstacksize",
        "pthread_create",
        "pthread_detach",
        "pthread_kill",
    }) |name| @export(&stub, .{ .name = name });
}
