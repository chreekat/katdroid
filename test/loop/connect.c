/* Connects to the abstract Unix socket named by its argument, and says whether
   it or Android let it. */
#include <errno.h>
#include <poll.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>

int main(int count, char **arguments) {
    if (count != 2) return 2;
    struct sockaddr_un address = { .sun_family = AF_UNIX };
    int length = snprintf(address.sun_path + 1, sizeof address.sun_path - 1, "%s", arguments[1]);
    int connected = socket(AF_UNIX, SOCK_STREAM, 0);
    if (connect(connected, (struct sockaddr *)&address, offsetof(struct sockaddr_un, sun_path) + 1 + length)) {
        puts(strerror(errno));
        return 0;
    }
    /* It says nothing first to whom it lets in, and hangs up on others. */
    struct pollfd end = { .fd = connected, .events = POLLIN };
    puts(poll(&end, 1, 3000) ? "turned away" : "let in");
    return 0;
}
