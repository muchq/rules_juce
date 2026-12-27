#include <arpa/inet.h>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>

// Run the identical binary again outside the sandbox to rule out a missing
// fixture or a machine that never had a route in the first place.
int main(int argc, char** argv) {
    const bool control = argc == 2 && std::strcmp(argv[1], "--control") == 0;
    const char* checkout = std::getenv("ORIGINAL_README");
    if (!checkout || checkout[0] != '/' || (argc != 1 && !control))
        return 2;

    const int file = open(checkout, O_RDONLY);
    if (file == -1 && errno != EACCES && errno != EPERM && errno != ENOENT) {
        std::perror(checkout);
        return 1;
    }
    if (file != -1)
        close(file);

    // UDP connect selects a route without sending a packet. TEST-NET-1 is
    // reserved for documentation, so no DNS or external service is involved.
    const int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd == -1) {
        std::perror("socket");
        return 1;
    }
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_port = htons(443);
    inet_pton(AF_INET, "192.0.2.1", &address.sin_addr);
    const int result = connect(fd, reinterpret_cast<sockaddr*>(&address), sizeof(address));
    if (result == -1 && errno != EPERM && errno != EACCES && errno != ENETUNREACH) {
        std::perror("connect");
        return 1;
    }
    close(fd);

    const bool readable = file != -1;
    const bool routed = result == 0;
    std::printf("%s: original checkout %s, external UDP route %s\n",
                control ? "Control" : "Isolation probe",
                readable ? "readable" : "blocked", routed ? "available" : "blocked");
    return readable == control && routed == control ? 0 : 1;
}
