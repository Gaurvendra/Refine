#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
const char *predict_edits(const char *path, const int64_t *tokens, int count, int32_t *tags);
#ifdef __cplusplus
}
#endif
