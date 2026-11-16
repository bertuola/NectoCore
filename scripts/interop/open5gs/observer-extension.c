#include <freeDiameter/extension.h>
#include "observe-answer.h"

#include <unistd.h>

static struct fd_hook_hdl *handle;
static pthread_mutex_t output_lock = PTHREAD_MUTEX_INITIALIZER;

static void emit(const char *text)
{
    size_t remaining = strlen(text);
    pthread_mutex_lock(&output_lock);
    while (remaining) {
        ssize_t count = write(STDOUT_FILENO, text, remaining);
        if (count < 0 && errno == EINTR)
            continue;
        if (count <= 0) {
            static const char failure[] = "F7_ENDPOINT_ERROR=output_failed\n";
            (void)write(STDERR_FILENO, failure, sizeof(failure) - 1);
            _exit(EXIT_FAILURE);
        }
        remaining -= (size_t)count;
        text += count;
    }
    pthread_mutex_unlock(&output_lock);
}

static void observe(enum fd_hook_type type, struct msg *msg, struct peer_hdr *peer,
                    void *other, struct fd_hook_permsgdata *permsgdata, void *regdata)
{
    struct fd_cnx_rcvdata *received = other;
    char value[256], line[288];
    int status;
    (void)msg;
    (void)peer;
    (void)permsgdata;
    (void)regdata;
    if (type != HOOK_DATA_RECEIVED || received == NULL) {
        emit("F7_ENDPOINT_ERROR=invalid_hook\n");
        return;
    }
    status = f7_observe_answer(received->buffer, received->length, value, sizeof(value));
    if (status < 0) {
        emit("F7_ENDPOINT_ERROR=invalid_answer\n");
    } else if (status > 0) {
        int length = snprintf(line, sizeof(line), "F7_ENDPOINT=%s\n", value);
        if (length < 0 || (size_t)length >= sizeof(line))
            emit("F7_ENDPOINT_ERROR=output_overflow\n");
        else
            emit(line);
    }
}

static int initialize(char *configuration)
{
    if (configuration != NULL)
        return EINVAL;
    return fd_hook_register(HOOK_MASK(HOOK_DATA_RECEIVED), observe, NULL, NULL, &handle);
}

void fd_ext_fini(void)
{
    if (handle != NULL)
        fd_hook_unregister(handle);
}

EXTENSION_ENTRY("f7_endpoint_observer", initialize);
