#pragma once

#include <pluginterfaces/base/ipluginbase.h>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>

// Read what a VST3 host sees, independently of the processor's compile flags.
inline int checkBundle(const char* path, const char* category,
                       bool (*exercise)(Steinberg::IPluginFactory&, const Steinberg::TUID) = nullptr) {
    auto* module = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!module) {
        std::fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    using namespace Steinberg;
    auto enter = reinterpret_cast<bool (*)(void*)>(dlsym(module, "ModuleEntry"));
    auto leave = reinterpret_cast<bool (*)()>(dlsym(module, "ModuleExit"));
    auto factory = reinterpret_cast<IPluginFactory* (*)()>(dlsym(module, "GetPluginFactory"));
    if (!enter || !leave || !factory || !enter(module)) {
        std::fprintf(stderr, "Failed to enter VST3 module %s\n", path);
        dlclose(module);
        return 1;
    }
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
                matched = std::strcmp(entry.subCategories, category) == 0 &&
                          (!exercise || exercise(*base, entry.cid));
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
    if (auto* remaining = dlopen(path, RTLD_NOLOAD | RTLD_NOW)) {
        dlclose(remaining);
        std::fprintf(stderr, "Module still loaded after dlclose\n");
        return 1;
    }
    return matched && exited ? 0 : 1;
}
