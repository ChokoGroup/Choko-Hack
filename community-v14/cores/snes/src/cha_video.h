/* SPDX-License-Identifier: MIT */
/* Capcom allocates its texture from the initial 256x224 geometry.
 * Keep output fixed even when SNES games change hires/interlace/overscan. */
static uint16_t cha_packed_frame[256 * 224];
static uint16_t cha_average_rgb565(uint16_t a, uint16_t b)
{
   return ((a & 0xf7deu) >> 1) + ((b & 0xf7deu) >> 1) + (a & b & 0x0821u);
}
static void cha_video_refresh(const void *data, unsigned width, unsigned height, size_t pitch)
{
   unsigned y, x;
   if (!data) { video_cb(NULL, 256, 224, 512); return; }
   if (!width || !height || width > 512 || height > 512 || pitch < width * 2u)
   {
      if (log_cb) log_cb(RETRO_LOG_ERROR, "Invalid SNES frame dimensions/pitch\n");
      video_cb(NULL, 256, 224, 512); return;
   }
   if (width == 256 && height == 224 && pitch == 512)
   { video_cb(data, 256, 224, 512); return; }
   for (y = 0; y < 224; ++y)
   {
      const uint16_t *row = (const uint16_t *)((const uint8_t *)data + ((size_t)y * height / 224) * pitch);
      uint16_t *out = cha_packed_frame + y * 256;
      if (width == 256) memcpy(out, row, 512);
      else if (width == 512)
         for (x = 0; x < 256; ++x) out[x] = cha_average_rgb565(row[x * 2], row[x * 2 + 1]);
      else
         for (x = 0; x < 256; ++x) out[x] = row[x * width / 256];
   }
   video_cb(cha_packed_frame, 256, 224, 512);
}
