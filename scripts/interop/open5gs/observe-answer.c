#include "observe-answer.h"

#include <inttypes.h>
#include <stdio.h>

static uint32_t u24(const uint8_t *data)
{
    return ((uint32_t)data[0] << 16) | ((uint32_t)data[1] << 8) | data[2];
}

static uint32_t u32(const uint8_t *data)
{
    return ((uint32_t)data[0] << 24) | ((uint32_t)data[1] << 16) |
           ((uint32_t)data[2] << 8) | data[3];
}

int f7_observe_answer(const uint8_t *data, size_t length, char *output, size_t capacity)
{
    size_t offset;
    uint32_t command, application, result = 0;
    int found = 0, written;

    if (output == NULL || capacity == 0)
        return -1;
    output[0] = '\0';
    if (data == NULL || length < 20)
        return -1;
    command = u24(data + 5);
    application = u32(data + 8);
    if ((data[4] & 0x80) ||
        !((application == 16777251 && (command == 316 || command == 318)) ||
          (application == 0 && (command == 257 || command == 280 || command == 282))))
        return 0;
    if (data[0] != 1 || u24(data + 1) != length || (data[4] & 0x0f))
        return -1;

    /* RFC 6733 sections 3, 4.1 and 7.1: skip other AVPs without reading their values. */
    for (offset = 20; offset < length;) {
        size_t avp_length, padded, header;
        uint8_t flags;
        if (length - offset < 8)
            return -1;
        flags = data[offset + 4];
        header = (flags & 0x80) ? 12 : 8;
        avp_length = u24(data + offset + 5);
        padded = (avp_length + 3) & ~(size_t)3;
        if ((flags & 0x1f) || avp_length < header || padded > length - offset)
            return -1;
        if (u32(data + offset) == 268) {
            if (found || header != 8 || avp_length != 12)
                return -1;
            result = u32(data + offset + 8);
            found = 1;
        }
        offset += padded;
    }
    if (!found)
        return -1;
    written = snprintf(
        output, capacity,
        "{\"event\":\"f7.endpoint.answer_received\",\"command_code\":%" PRIu32
        ",\"application_id\":%" PRIu32 ",\"hop_by_hop_id\":%" PRIu32
        ",\"end_to_end_id\":%" PRIu32 ",\"result_code\":%" PRIu32 "}",
        command, application, u32(data + 12), u32(data + 16), result);
    if (written < 0 || (size_t)written >= capacity) {
        output[0] = '\0';
        return -1;
    }
    return 1;
}
