#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

extern bool ta_can_pair(uint64_t first, uint64_t second, uint64_t budget);
extern uint64_t ta_cli(const uint8_t *args_ptr, size_t args_len, uint8_t *out_ptr, size_t out_len);
extern uint64_t ta_component_palette(uint8_t *out_ptr, size_t out_len);
extern bool ta_corner(const uint8_t *position_ptr, size_t position_len, const double *area_ptr, size_t area_len, const double *point_ptr, size_t point_len, bool nearby, double *rect_ptr, size_t rect_len);
extern bool ta_disclose(const uint8_t *current_ptr, size_t current_len, const uint8_t *clicked_ptr, size_t clicked_len);
extern uint64_t ta_form(const uint8_t *pane_ptr, size_t pane_len, const uint8_t *settings_ptr, size_t settings_len, uint8_t *out_ptr, size_t out_len);
extern uint64_t ta_output_suffix(uint64_t mode, uint64_t attempt, uint64_t codec, bool long_jpeg, uint8_t *buffer_ptr, size_t buffer_len);
extern uint64_t ta_preset(const uint8_t *settings_ptr, size_t settings_len, uint8_t *out_ptr, size_t out_len);
extern uint64_t ta_queue(const uint8_t *state_ptr, size_t state_len, const uint8_t *event_ptr, size_t event_len, uint8_t *out_ptr, size_t out_len);
extern uint64_t ta_row_fill(bool active, uint64_t interaction, uint64_t selected_fill);
extern uint64_t ta_sidebar(uint8_t *out_ptr, size_t out_len);
extern uint64_t ta_summary(const uint8_t *state_ptr, size_t state_len, uint8_t *out_ptr, size_t out_len);
extern bool ta_table(double width, double *columns_ptr, size_t columns_len);
extern uint64_t ta_write_mode(const uint64_t *info_ptr, size_t info_len, uint64_t input_bytes, uint64_t extension, uint64_t flags);
extern const uint8_t *ta_encode(const uint8_t *input_ptr, size_t input_len, const uint8_t *options_ptr, size_t options_len, uint64_t *info_ptr, size_t info_len);
