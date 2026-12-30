// Stage a tree artifact without invoking host tools or installing into a DAW.
#include <filesystem>

int main(int argc, char** argv) {
    if (argc < 4 || argc > 6)
        return 1;
    namespace fs = std::filesystem;
    const auto contents = fs::path(argv[1]) / "Contents";
    const auto executable = contents / argv[2];
    fs::create_directories(executable.parent_path());
    fs::copy_file(argv[3], executable);
    fs::permissions(executable, fs::perms::owner_all | fs::perms::group_read |
                                    fs::perms::group_exec | fs::perms::others_read |
                                    fs::perms::others_exec);
    if (argc > 4)
        fs::copy_file(argv[4], contents / "Info.plist");
    if (argc > 5) {
        fs::create_directories(contents / "Resources");
        fs::copy_file(argv[5], contents / "Resources" / "icon.icns");
    }
}
