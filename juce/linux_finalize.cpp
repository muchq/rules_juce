// Zig 0.15.2 links shared objects without crtbeginS.o's .fini_array hook.
// Without it, glibc calls the plug-in's static destructors at process exit,
// after a host that used dlclose has already unmapped their code. Scope the
// cleanup to this DSO. __cxa_finalize runs each registration at most once,
// including when a toolchain also supplies the usual CRT hook.
extern "C" void __cxa_finalize(void*);
extern "C" void* __dso_handle;

__attribute__((destructor)) static void finalizePlugin() {
    __cxa_finalize(&__dso_handle);
}
