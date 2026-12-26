#include "tests/binary_data/Fixtures.h"

int main() {
    using namespace Fixtures;
    if (data_empty_datSize != 0 || data_empty_dat[0] != 0 ||
        data_all_bytes_binSize != 256 || data_all_bytes_bin[256] != 0)
        return 1;
    for (unsigned i = 0; i < 256; ++i)
        if (data_all_bytes_bin[i] != i)
            return 1;
}
