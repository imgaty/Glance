//
//  Support.h
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

#include <mach-o/loader.h>
#include <stddef.h>
#include <stdint.h>

/// The loaded library whose path ends so, and the Swift types and protocols it has: offsets, each from its own place.
const struct mach_header_64 *library_named(const char *end);
const int32_t *swift_types(const struct mach_header_64 *library, size_t *count);
const int32_t *swift_protocols(const struct mach_header_64 *library, size_t *count);
/// A type from the function that gives it, which isn't signed as one that's called has to be.
const void *type_from(const void *function);
/// A type from its name as Swift writes it, in an enum or a struct whose description that is.
const void *type_named(const uint8_t *name, size_t length, const void *description);
/// A pointer without its signature.
const void *unsigned_pointer(const void *pointer);
void *new_object(const void *type, size_t size, size_t mask);
/// Room of its own for what a case of an enum carries, where that's kept apart.
typedef struct { void *object, *value; } Box;
Box new_box(const void *type);
/// Makes what's at `value` that case of an enum.
void set_case(void *value, uint32_t tag, const void *type);
/// What a function of a Swift type that takes nothing gives, such as one that makes it.
void *swift_given(const void *function, const void *type);
/// Has a function of Swift's that sets something of a value set it.
void swift_set(const void *function, const void *to, void *value);
/// What a type does of what a protocol asks for, or NULL.
const void *swift_does(const void *type, const void *protocol);
/// Calls a function of Swift's that's only been found, or is signed for a place it was in: what it's a function of, room for
/// what it gives where that's more than an object, and up to four things it's told.
void *swift_call(const void *function, const void *of, void *result, const void *one, const void *two, const void *three, const void *four);
/// FaceTime's own model for the notice of a call (see `CallPill`), made by its own function for that. What may be of any type
/// is handed over by where it is.
void *new_call_model(const void *function, const void *type, void *call, const void *as_call, const void *center, const void *reminder, const void *presenter, void *facade, const void *const is_locked[2], void *features);
/// From here on this program reaches neither what asks the user for a permission, nor the Mac's real calls, nor its
/// translator, which turns it away and which Apple's code for a call would ask again without end. 0 if that worked.
int keep_to_itself(void);
