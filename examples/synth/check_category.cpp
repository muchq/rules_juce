#include "examples/vst3_host.h"

int main(int argc, char** argv) {
    return argc == 3 ? checkBundle(argv[1], argv[2]) : 1;
}
