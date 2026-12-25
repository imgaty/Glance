//
//  Support.h
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

#include <mach-o/loader.h>
#include <stddef.h>
#include <stdint.h>

/// The loaded library whose path ends so, and the Swift types it has: offsets, each from its own place.
const struct mach_header_64 *library_named(const char *end);
const int32_t *swift_types(const struct mach_header_64 *library, size_t *count);
/// A type from the function that gives it, which isn't signed as one that's called has to be.
const void *type_from(const void *function);
/// A type from its name as Swift writes it, in an enum or a struct whose description that is.
const void *type_named(const uint8_t *name, size_t length, const void *description);
/// A pointer without its signature.
const void *unsigned_pointer(const void *pointer);
void *new_object(const void *type, size_t size, size_t mask);
/// Makes what's at `value` that case of an enum.
void set_case(void *value, uint32_t tag, const void *type);
/// From here on this program can't ask macOS for any permission, whatever it runs. 0 if that worked.
int ask_for_nothing(void);
