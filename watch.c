#include "control.h"
#include <fcntl.h>
#include <spawn.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>
#include <errno.h>

extern char **environ;

static Boolean isPin(EventRef event, void *unused) {
    return GetEventClass(event) == kEventClassKeyboard && GetEventKind(event) == kEventHotKeyPressed;
}

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    int lock = open(argv[1], O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0600);
    if (lock < 0) return errno == EWOULDBLOCK ? 0 : 1;
    int queue = kqueue();
    struct kevent event;
    EV_SET(&event, lock, EVFILT_VNODE, EV_ADD, NOTE_DELETE, 0, NULL);
    if (kevent(queue, &event, 1, NULL, 0, NULL) < 0) return 1;
    EventHotKeyRef shortcut = NULL;
    registerPin(&shortcut);
    const struct timespec interval = {0, 0};
    EventQueueRef events = GetMainEventQueue();
    // 删除锁文件即退出；菜单和截图期间暂停检测。
    for (;;) {
        int n = kevent(queue, NULL, 0, &event, 1, &interval);
        if (n < 0 && errno == EINTR) continue;
        if (n != 0) break;
        // ReceiveNextEvent 会额外常驻约 3 MiB，直接读取 Carbon 队列。
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.025, false);
        bool pin = FindSpecificEventInQueue(events, isPin, NULL) != NULL;
        FlushEventQueue(events);
        if (pin) {
            UnregisterEventHotKey(shortcut);
        } else if (!controlPressedTwice()) continue;
        char *args[] = {argv[2], pin ? "--pin" : "--menu", NULL};
        pid_t pid;
        if (posix_spawn(&pid, argv[2], NULL, NULL, args, environ)) return 1;
        while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {}
        if (pin) registerPin(&shortcut);
    }
    return 0;
}
