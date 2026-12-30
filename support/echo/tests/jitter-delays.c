/** Verify the installed image can apply Direct EchoLink timing to a live
 * context. */
#include "rptadv_jitter_adapter.h"

#include <stddef.h>
#include <stdio.h>

int main(void) {
  const rptadv_jitter_descriptor_v1 *api =
      rptadv_jitter_adapter_descriptor_v1();
  if (!api || api->abi_version != RPTADV_JITTER_ABI_VERSION ||
      api->struct_size < offsetof(rptadv_jitter_descriptor_v1, set_delays) +
                             sizeof(api->set_delays) ||
      !api->create || !api->destroy || !api->set_delays) {
    fputs("Missing jitter delay-update capability\n", stderr);
    return 1;
  }
  const rptadv_jitter_config_v1 config = {.struct_size = sizeof(config),
                                          .abi_version =
                                              RPTADV_JITTER_ABI_VERSION,
                                          .clock_rate_hz = 8000,
                                          .minimum_delay = 160,
                                          .initial_delay = 320,
                                          .maximum_delay = 960,
                                          .adjustment_step = 160,
                                          .concealment_span = 160,
                                          .maximum_packets = 4,
                                          .maximum_payload_bytes = 256};
  void *context = NULL;
  if (api->create(&config, &context) != 0 || !context) {
    fputs("Failed to create 8 kHz jitter context\n", stderr);
    return 1;
  }
  int status = api->set_delays(context, 320, 640, 1280);
  api->destroy(context);
  if (status != 0)
    fprintf(stderr, "Jitter delay update returned %d\n", status);
  return status != 0;
}
