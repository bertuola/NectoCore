#ifndef F7_OBSERVE_ANSWER_H
#define F7_OBSERVE_ANSWER_H

#include <stddef.h>
#include <stdint.h>

/* Read-only RFC 6733 sections 5.3, 5.4, 5.5 / S6a answer observer:
 * 1 observed, 0 ignored, -1 invalid. No identity, control or subscriber values are copied. */
int f7_observe_answer(const uint8_t *data, size_t length, char *output, size_t capacity);

#endif
