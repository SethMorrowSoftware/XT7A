/* Blur external for LiveCode - Haiku x86_64 build
 *
 * This implements a simple box blur algorithm compatible with the
 * original blur-1.1.53 external. The API is:
 *   blur("theOriginalImageData", the width of image 1, the height of image 1, "theNewImageData", radius)
 */

#include <cstdlib>
#include <cstring>
#include <cstdio>

#include <revolution/external.h>

extern "C" void getXtable();

// Box blur function
// Args: p_arguments[0] = input image data (char*)
//       p_arguments[1] = width (as string)
//       p_arguments[2] = height (as string)
//       p_arguments[3] = output image data variable name (char*)
//       p_arguments[4] = radius (as string)
static void blur_handler(char *p_arguments[], int p_argument_count,
                         char **r_result, Bool *r_pass, Bool *r_error)
{
    *r_error = False;
    *r_pass = False;

    if (p_argument_count < 5)
    {
        *r_error = True;
        *r_result = strdup("invalid arguments");
        return;
    }

    int t_width = atoi(p_arguments[1]);
    int t_height = atoi(p_arguments[2]);
    int t_radius = atoi(p_arguments[4]);

    if (t_width <= 0 || t_height <= 0)
    {
        *r_error = True;
        *r_result = strdup("invalid image heigth/width");
        return;
    }

    // Get the input image data
    char *t_input = p_arguments[0];
    if (t_input == NULL)
    {
        *r_error = True;
        *r_result = strdup("unable to get image data");
        return;
    }

    // Clamp radius
    if (t_radius < 1)
        t_radius = 1;
    if (t_radius > 50)
        t_radius = 50;

    int t_rowbytes = t_width * 4; // RGBA
    int t_size = t_rowbytes * t_height;

    // Allocate output buffer
    unsigned char *t_output = (unsigned char *)malloc(t_size);
    if (t_output == NULL)
    {
        *r_error = True;
        *r_result = strdup("unable to allocate memory");
        return;
    }

    unsigned char *t_input_data = (unsigned char *)t_input;

    // Simple box blur - horizontal pass then vertical pass
    // Horizontal pass
    unsigned char *t_temp = (unsigned char *)malloc(t_size);
    if (t_temp == NULL)
    {
        free(t_output);
        *r_error = True;
        *r_result = strdup("unable to allocate memory");
        return;
    }

    // Horizontal blur
    for (int y = 0; y < t_height; y++)
    {
        for (int x = 0; x < t_width; x++)
        {
            int r_sum = 0, g_sum = 0, b_sum = 0, a_sum = 0;
            int count = 0;
            int x_start = x - t_radius;
            if (x_start < 0) x_start = 0;
            int x_end = x + t_radius;
            if (x_end >= t_width) x_end = t_width - 1;

            for (int i = x_start; i <= x_end; i++)
            {
                int idx = (y * t_width + i) * 4;
                r_sum += t_input_data[idx];
                g_sum += t_input_data[idx + 1];
                b_sum += t_input_data[idx + 2];
                a_sum += t_input_data[idx + 3];
                count++;
            }

            int out_idx = (y * t_width + x) * 4;
            t_temp[out_idx] = r_sum / count;
            t_temp[out_idx + 1] = g_sum / count;
            t_temp[out_idx + 2] = b_sum / count;
            t_temp[out_idx + 3] = a_sum / count;
        }
    }

    // Vertical blur
    for (int x = 0; x < t_width; x++)
    {
        for (int y = 0; y < t_height; y++)
        {
            int r_sum = 0, g_sum = 0, b_sum = 0, a_sum = 0;
            int count = 0;
            int y_start = y - t_radius;
            if (y_start < 0) y_start = 0;
            int y_end = y + t_radius;
            if (y_end >= t_height) y_end = t_height - 1;

            for (int i = y_start; i <= y_end; i++)
            {
                int idx = (i * t_width + x) * 4;
                r_sum += t_temp[idx];
                g_sum += t_temp[idx + 1];
                b_sum += t_temp[idx + 2];
                a_sum += t_temp[idx + 3];
                count++;
            }

            int out_idx = (y * t_width + x) * 4;
            t_output[out_idx] = r_sum / count;
            t_output[out_idx + 1] = g_sum / count;
            t_output[out_idx + 2] = b_sum / count;
            t_output[out_idx + 3] = a_sum / count;
        }
    }

    free(t_temp);

    // Set the output variable
    int t_success = 0;
    SetVariable(p_arguments[3], (char *)t_output, &t_success);

    free(t_output);

    *r_result = strdup("");
}

EXTERNAL_BEGIN_DECLARATIONS("blur")
    EXTERNAL_DECLARE_FUNCTION("blur", blur_handler)
EXTERNAL_END_DECLARATIONS
