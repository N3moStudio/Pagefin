#include "detector.h"
#include <cstdio>
#include <cstring>
#include <vector>

// Deliberately no filenames, clip metadata, previous frames or ground truth.
// Optional tracking sees only past and current corners within one clip.
int main(int argc, char **argv) {
    bool track = argc == 2 && std::strcmp(argv[1], "--track") == 0;
    if (argc > 1 && !track)
        return 2;
    PFTracker state{};
    std::vector<uint8_t> bytes(PF_BYTES);
    for (;;) {
        size_t count = std::fread(bytes.data(), 1, bytes.size(), stdin);
        if (count == 0 && std::feof(stdin))
            return 0;
        if (count != bytes.size()) {
            std::fprintf(stderr, "Incomplete RGB frame\n");
            return 1;
        }
        double corners[8];
        int mode = pf_detect(bytes.data(), count, corners);
        if (track)
            mode = pf_track(&state, mode, corners);
        if (!mode)
            std::puts("-");
        else {
            for (double value : corners)
                std::printf("%.12f ", value);
            std::printf("%d\n", mode);
        }
        if (std::fflush(stdout) == EOF)
            return 1;
    }
}
