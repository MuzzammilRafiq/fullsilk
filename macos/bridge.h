#pragma once
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// Objective-C host functions called by Silk
int32_t fb_host_run_gui(int32_t argc, char **argv);
int32_t fb_host_open_files_in_app(const char *filesJson);

// Silk exported functions called by Objective-C host
void fb_silk_free(char *ptr);
void fb_silk_init(const char *themesDir, const char *catalogJson, int32_t testing);
void fb_silk_set_system_dark(int32_t dark);
int32_t fb_silk_set_access(uint64_t level);
int32_t fb_silk_poll_agent(void);

char *fb_silk_parse_page(const char *src, uint64_t generation, int32_t editingProps);
char *fb_silk_highlight(const char *lang, const char *code);
char *fb_silk_language_catalog(void);
char *fb_silk_tint_svg(const char *svg, const char *themeJson);
char *fb_silk_export_html(const char *title, const char *src);
char *fb_silk_paste_html(const char *html);

char *fb_silk_smart_return(const char *src, uint64_t caret, uint64_t selected);
char *fb_silk_format_action(const char *src, const char *op, uint64_t selStart, uint64_t selLen);
int32_t fb_silk_is_table_cell(const char *src, uint64_t caret);
char *fb_silk_slash_commands(const char *query);
char *fb_silk_stats(const char *src, uint64_t caret);

char *fb_silk_find(const char *src, const char *query, int32_t exact, int32_t useRegex);
char *fb_silk_replace_all(const char *src, const char *query, const char *repl, int32_t exact, int32_t useRegex);

char *fb_silk_themes_json(void);
char *fb_silk_active_theme_json(void);
char *fb_silk_theme_preview(const char *base, const char *colorsJson);
char *fb_silk_theme_create(const char *name, const char *base, const char *colorsJson);
char *fb_silk_theme_use(const char *name);
char *fb_silk_theme_pair(const char *light, const char *dark);
char *fb_silk_gallery_svg(const char *themeJson);
char *fb_silk_mcp_config(const char *binPath, uint64_t access);

void fb_silk_sync_tabs(const char *tabsJson, size_t activeIndex);
char *fb_silk_snapshot_tabs(void);
int32_t fb_silk_validate_image_url(const char *url);
int32_t fb_silk_is_markdown_path(const char *path);

#ifdef __cplusplus
}
#endif
