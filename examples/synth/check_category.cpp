#include <pluginterfaces/base/ipluginbase.h>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>

// Read what a VST3 host sees, independently of the processor's compile flags.
int main(int argc, char** argv) {
    if (argc != 3)
        return 1;
    auto* module = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!module) {
        std::fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    using namespace Steinberg;
    auto enter = reinterpret_cast<bool (*)(void*)>(dlsym(module, "ModuleEntry"));
    auto leave = reinterpret_cast<bool (*)()>(dlsym(module, "ModuleExit"));
    auto factory = reinterpret_cast<IPluginFactory* (*)()>(dlsym(module, "GetPluginFactory"));
    if (!enter || !leave || !factory || !enter(module))
        return 1;
    auto* base = factory();
    void* result = nullptr;
    bool matched = false;
    if (base && base->queryInterface(IPluginFactory2_iid, &result) == kResultOk) {
        auto* info = static_cast<IPluginFactory2*>(result);
        for (int i = 0; i < info->countClasses(); ++i) {
            PClassInfo2 entry{};
            if (info->getClassInfo2(i, &entry) == kResultOk &&
                std::strcmp(entry.category, "Audio Module Class") == 0) {
                std::printf("%s reports %s\n", entry.name, entry.subCategories);
                matched = std::strcmp(entry.subCategories, argv[2]) == 0;
                break;
            }
        }
        info->release();
    }
    if (base)
        base->release();
    const bool exited = leave();
    if (dlclose(module) != 0) {
        std::fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    if (dlopen(argv[1], RTLD_NOLOAD | RTLD_NOW)) {
        std::fprintf(stderr, "Module still loaded after dlclose\n");
        return 1;
    }
    return matched && exited ? 0 : 1;
}
