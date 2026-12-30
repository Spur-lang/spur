// Calls the helpers of generated code and the runtime with the same bad and
// good arguments. Both must give the same answer and leave the same trap.
#include <stdint.h>
#include <stddef.h>
extern int64_t spur_runtime_set_trap(int64_t), spur_runtime_take_arith_error(void), spur_runtime_list_new(void), spur_runtime_list_len(int64_t);
extern int64_t spur_runtime_list_get(int64_t, int64_t), spur_runtime_list_push(int64_t, int64_t), spur_runtime_list_slot(int64_t, int64_t, int64_t);
extern int64_t spur_runtime_list_append_slot(int64_t, int64_t), spur_runtime_own_new(int64_t), spur_runtime_own_data(int64_t);
extern int64_t spur_runtime_str_from_utf8(intptr_t, int64_t), spur_runtime_str_from_utf8_owned(intptr_t, int64_t);
extern int64_t spur_runtime_map_new(void), spur_runtime_bytes_new(void), spur_runtime_live_allocations(void);
extern int64_t spur_runtime_list_clone(int64_t), spur_runtime_list_retain(int64_t), spur_runtime_list_cow(int64_t);
extern int64_t spur_runtime_list_drop(int64_t), spur_runtime_list_set(int64_t, int64_t, int64_t);
extern int64_t spur_runtime_share_promote(int64_t), spur_runtime_handle_retain(int64_t);
extern void spur_runtime_handle_release(int64_t, int64_t), spur_runtime_reset_runtime(void);
#include <assert.h>
#include <stdio.h>

int64_t __spur_list_length(int64_t handle);
const int64_t *__spur_list_word(int64_t handle, int64_t index);
const void *__spur_list_slot(int64_t handle, int64_t index, int64_t width);
const void *__spur_own_data(int64_t handle);
int64_t spur_fn_checks(void);
int64_t spur_fn_wordAt(int64_t list, int64_t index);
int64_t spur_fn_total(int64_t list);
_Bool spur_fn_flagAt(int64_t list, int64_t index);

typedef struct { int64_t row, column; } Spot;

static int compared;

// An earlier trap stays, so each question is asked with and without one.
static void compare(int64_t handle, int64_t index) {
    for (int64_t earlier = 0; earlier < 7; earlier += 6) {
        if (earlier) spur_runtime_set_trap(earlier);
        int64_t word = spur_runtime_list_get(handle, index), trap = spur_runtime_take_arith_error();
        if (earlier) spur_runtime_set_trap(earlier);
        const int64_t *found = __spur_list_word(handle, index);
        assert(spur_runtime_take_arith_error() == trap && (found ? *found : 0) == word);
        assert(earlier || !found == !!trap);

        if (earlier) spur_runtime_set_trap(earlier);
        word = spur_fn_wordAt(handle, index);
        assert(spur_runtime_take_arith_error() == trap);
        assert(trap || (found && word == *found));

        const int64_t widths[] = {0, 1, 8, 16, 24};
        for (size_t position = 0; position < sizeof(widths) / sizeof(*widths); ++position) {
            int64_t width = widths[position];
            if (earlier) spur_runtime_set_trap(earlier);
            int64_t slot = spur_runtime_list_slot(handle, index, width);
            trap = spur_runtime_take_arith_error();
            if (earlier) spur_runtime_set_trap(earlier);
            assert((intptr_t)__spur_list_slot(handle, index, width) == slot && spur_runtime_take_arith_error() == trap);
        }

        if (earlier) spur_runtime_set_trap(earlier);
        int64_t length = spur_runtime_list_len(handle);
        trap = spur_runtime_take_arith_error();
        if (earlier) spur_runtime_set_trap(earlier);
        assert(__spur_list_length(handle) == length && spur_runtime_take_arith_error() == trap);

        if (earlier) spur_runtime_set_trap(earlier);
        int64_t data = spur_runtime_own_data(handle);
        trap = spur_runtime_take_arith_error();
        if (earlier) spur_runtime_set_trap(earlier);
        assert((intptr_t)__spur_own_data(handle) == data && spur_runtime_take_arith_error() == trap);
        ++compared;
    }
}

#include "list_writes.inc"

static void compare_indices(int64_t handle) {
    const int64_t indices[] = {0, 1, 2, 3, 4, -1, 1000, INT64_MAX, INT64_MIN, INT64_C(1) << 32, INT64_C(1) << 61};
    for (size_t position = 0; position < sizeof(indices) / sizeof(*indices); ++position)
        compare(handle, indices[position]);
}

int main(void) {
    int64_t words = spur_runtime_list_new(), empty = spur_runtime_list_new(), spots = spur_runtime_list_new(), flags = spur_runtime_list_new();
    int64_t text = spur_runtime_str_from_utf8_owned((intptr_t) "longer than seven bytes", 23);
    int64_t map = spur_runtime_map_new(), bytes = spur_runtime_bytes_new(), box = spur_runtime_own_new(7);
    for (int64_t index = 0; index < 4; ++index) {
        spur_runtime_list_push(words, index * 11 - 5);
        *(Spot *)(intptr_t)spur_runtime_list_append_slot(spots, sizeof(Spot)) = (Spot){index, -index};
        *(char *)(intptr_t)spur_runtime_list_append_slot(flags, 1) = index % 2;
    }
    int64_t clone = spur_runtime_list_clone(words), shared = spur_runtime_list_clone(words);
    assert(spur_runtime_share_promote(shared) == shared);
    const int64_t handles[] = {words, empty, spots, flags, clone, shared, text, map, bytes, box, 0, -1, -2, INT64_MIN,
                               INT64_MIN + 1, spur_runtime_str_from_utf8((intptr_t) "short", 5)};
    for (size_t position = 0; position < sizeof(handles) / sizeof(*handles); ++position)
        compare_indices(handles[position]);
#ifdef SPUR_RT_CHECKED_SLOTS
    // Only checked slots recognize a handle after its end, or one that never was.
    int64_t stale = spur_runtime_list_new();
    spur_runtime_list_push(stale, 1);
    spur_runtime_list_drop(stale);
    compare_indices(stale);
    compare_indices(spur_runtime_list_new());
    compare_indices(INT64_C(1) << 40 | 1);
#endif
    check_owners(8);
    check_owners(1);
    check_flags(flags);
    // Writes after a read give the clone a buffer of its own.
    assert(spur_runtime_list_set(words, 0, 99) && spur_fn_wordAt(words, 0) == 99 && spur_fn_wordAt(clone, 0) == -5);
    assert(spur_fn_total(words) == 99 + 6 + 17 + 28 && spur_fn_total(clone) == 46 && spur_fn_total(empty) == 0);
    spur_fn_total(map);
    assert(spur_runtime_take_arith_error() == 1);
    int64_t live = spur_runtime_live_allocations();
    int64_t passed = spur_fn_checks(), trap = spur_runtime_take_arith_error();
    printf("%d comparisons, checks %lld, trap %lld\n", compared, (long long)passed, (long long)trap);
    assert(passed == 1 && !trap && spur_runtime_live_allocations() == live);
    spur_runtime_reset_runtime();
    return 0;
}
