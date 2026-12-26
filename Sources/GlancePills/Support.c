//
//  Support.c
//  GlancePills
//
//  Created by Gaty on 25/12/2026.
//

#include "Support.h"

#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <ptrauth.h>
#include <string.h>

const struct mach_header_64 *library_named(const char *end) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (strlen(name) >= strlen(end) && strcmp(name + strlen(name) - strlen(end), end) == 0) return (const struct mach_header_64 *)_dyld_get_image_header(i);
    }
    return NULL;
}

static const int32_t *list(const struct mach_header_64 *library, const char *section, size_t *count) {
    unsigned long size = 0;
    const int32_t *list = (const int32_t *)getsectiondata(library, "__TEXT", section, &size);
    *count = size / sizeof(int32_t);
    return list;
}
const int32_t *swift_types(const struct mach_header_64 *library, size_t *count) { return list(library, "__swift5_types", count); }
const int32_t *swift_protocols(const struct mach_header_64 *library, size_t *count) { return list(library, "__swift5_protos", count); }

typedef struct { const void *type; size_t state; } Response;
typedef Response (*Accessor)(size_t);

const void *type_from(const void *function) {
    return ((Accessor)ptrauth_sign_unauthenticated(function, ptrauth_key_function_pointer, ptrauth_function_pointer_type_discriminator(Accessor)))(0).type;
}

extern const void *swift_getTypeByMangledNameInContext(const uint8_t *, size_t, const void *, const void *const *);
const void *type_named(const uint8_t *name, size_t length, const void *description) { return swift_getTypeByMangledNameInContext(name, length, description, NULL); }

const void *unsigned_pointer(const void *pointer) { return ptrauth_strip(pointer, ptrauth_key_asda); }

extern void *swift_allocObject(const void *type, size_t size, size_t mask);
void *new_object(const void *type, size_t size, size_t mask) { return swift_allocObject(type, size, mask); }

extern Box swift_allocBox(const void *type);
Box new_box(const void *type) { return swift_allocBox(type); }

#define SWIFT __attribute__((swiftcall))
#define SELF __attribute__((swift_context))
typedef void *(*Given)(SELF const void *) SWIFT;
void *swift_given(const void *function, const void *type) { return ((Given)function)(type); }

typedef void (*Set)(const void *, SELF void *) SWIFT;
void swift_set(const void *function, const void *to, void *value) { ((Set)function)(to, value); }

extern const void *swift_conformsToProtocol(const void *type, const void *protocol);
const void *swift_does(const void *type, const void *protocol) { return swift_conformsToProtocol(type, protocol); }

typedef void *(*Called)(const void *, const void *, const void *, const void *, SELF const void *) SWIFT;
typedef void (*Giving)(__attribute__((swift_indirect_result)) void *, const void *, const void *, const void *, const void *, SELF const void *) SWIFT;
#define SIGNED(function, kind) ((kind)ptrauth_sign_unauthenticated(ptrauth_strip(function, ptrauth_key_asia), ptrauth_key_function_pointer, ptrauth_function_pointer_type_discriminator(kind)))
void *swift_call(const void *function, const void *of, void *result, const void *one, const void *two, const void *three, const void *four) {
    if (!result) return SIGNED(function, Called)(one, two, three, four, of);
    SIGNED(function, Giving)(result, one, two, three, four, of);
    return NULL;
}

typedef void *(*NewModel)(void *, const void *, const void *, const void *, const void *, void *, const void *, const void *, void *, SELF const void *) SWIFT;
void *new_call_model(const void *function, const void *type, void *call, const void *as_call, const void *center, const void *reminder, const void *presenter, void *facade, const void *const is_locked[2], void *features) {
    return ((NewModel)function)(call, as_call, center, reminder, presenter, facade, is_locked[0], is_locked[1], features, type);
}

typedef void (*Injector)(void *, uint32_t, const void *);

void set_case(void *value, uint32_t tag, const void *type) {
    // The last of what an enum's type can do with a value, after its eleven words for any type's and two more of an enum's.
    const char *witnesses = ptrauth_strip(((const void *const *)type)[-1], ptrauth_key_asda);
    SIGNED(*(const void *const *)(witnesses + 13 * sizeof(void *)), Injector)(value, tag, type);
}

extern int sandbox_init(const char *profile, uint64_t flags, char **error);
int keep_to_itself(void) {
    char *error = NULL;
    return sandbox_init(
        "(version 1)(allow default)(deny mach-lookup (with no-log) (global-name \"com.apple.tccd\") (global-name \"com.apple.tccd.system\") "
        "(global-name \"com.apple.translationd\") (global-name-prefix \"com.apple.telephonyutilities.callservicesdaemon\"))",
        0, &error);
}
