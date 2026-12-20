/*
 * glibc-checker — report the highest GLIBC_ version requirement of an ELF binary
 *
 * Usage: glibc-checker <binary>
 *
 * Prints the highest glibc version required by the binary (e.g. "2.34"),
 * or "false" if the file has no glibc version requirements.
 *
 * Exit status: 0 = version printed, 1 = no glibc requirement, 2 = bad input.
 *
 * Works by scanning the .gnu.version_r (needed version) and
 * .gnu.version_d (defined version) sections for "GLIBC_X.Y[.Z]" names.
 * No binutils or libelf dependency — plain ELF parsing.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>

#define SHT_GNU_VERDEF  0x6ffffffd
#define SHT_GNU_VERNEED 0x6ffffffe

static uint8_t *g_data;
static size_t g_size;
static bool g_is64;
static bool g_bigend; /* target endianness; host assumed little-endian */

static uint16_t rd16(const uint8_t *p)
{
	uint16_t v;
	memcpy(&v, p, 2);
	if (g_bigend)
		v = (uint16_t)((v >> 8) | (v << 8));
	return v;
}

static uint32_t rd32(const uint8_t *p)
{
	uint32_t v;
	memcpy(&v, p, 4);
	if (g_bigend)
		v = (v >> 24) | ((v >> 8) & 0xff00) | ((v << 8) & 0xff0000) | (v << 24);
	return v;
}

static uint64_t rd64(const uint8_t *p)
{
	uint64_t v;
	memcpy(&v, p, 8);
	if (g_bigend)
		v = __builtin_bswap64(v);
	return v;
}

/* Compare version component lists. a/b are digit strings starting at "GLIBC_"
 * prefix, e.g. "2.34" or "2.2.5". Returns <0,0,>0. */
static int vercmp(const char *a, const char *b)
{
	while (*a || *b)
	{
		long va = strtol(a, NULL, 10);
		long vb = strtol(b, NULL, 10);
		if (va != vb)
			return va < vb ? -1 : 1;
		/* skip digits */
		while (*a >= '0' && *a <= '9') a++;
		while (*b >= '0' && *b <= '9') b++;
		if (*a == '.') a++;
		if (*b == '.') b++;
	}
	return 0;
}

static bool parse_glibc_name(const char *name, const char **r_ver)
{
	static const char prefix[] = "GLIBC_";
	if (strncmp(name, prefix, sizeof(prefix) - 1) != 0)
		return false;
	const char *v = name + sizeof(prefix) - 1;
	if (*v < '0' || *v > '9')
		return false; /* skips GLIBC_PRIVATE etc. */
	*r_ver = v;
	return true;
}

static const char *dynstr_at(const uint8_t *dynstr, size_t dynstr_size, uint32_t off)
{
	if (off >= dynstr_size)
		return "";
	return (const char *)dynstr + off;
}

static void scan_verneed(uint64_t off, uint64_t size, uint32_t link,
                         const uint8_t *dynstr, size_t dynstr_size,
                         const char **r_max)
{
	/* ElfXX_Verneed: vd_version u16, vd_cnt u16, vd_file u32, vd_aux u32, vd_next u32 */
	const uint8_t *p = g_data + off;
	const uint8_t *end = p + size;
	while (p + 16 <= end)
	{
		uint32_t vn_aux = rd32(p + 8);
		uint32_t vn_next = rd32(p + 12);
		/* ElfXX_Vernaux: vna_hash u32, vna_flags u16, vna_other u16, vna_name u32, vna_next u32 */
		const uint8_t *aux = p + vn_aux;
		while (aux + 16 <= end)
		{
			const char *name = dynstr_at(dynstr, dynstr_size, rd32(aux + 8));
			const char *ver;
			if (parse_glibc_name(name, &ver) && (*r_max == NULL || vercmp(ver, *r_max) > 0))
				*r_max = ver;
			uint32_t vna_next = rd32(aux + 12);
			if (vna_next == 0)
				break;
			aux += vna_next;
		}
		if (vn_next == 0)
			break;
		p += vn_next;
	}
	(void)link;
}

static void scan_verdef(uint64_t off, uint64_t size,
                        const uint8_t *dynstr, size_t dynstr_size,
                        const char **r_max)
{
	/* ElfXX_Verdef: vd_version u16, vd_flags u16, vd_ndx u16, vd_cnt u16,
	 *               vd_hash u32, vd_aux u32, vd_next u32 */
	const uint8_t *p = g_data + off;
	const uint8_t *end = p + size;
	while (p + 20 <= end)
	{
		uint32_t vd_aux = rd32(p + 12);
		uint32_t vd_next = rd32(p + 16);
		/* ElfXX_Verdaux: vda_name u32, vda_next u32 */
		const uint8_t *aux = p + vd_aux;
		while (aux + 8 <= end)
		{
			const char *name = dynstr_at(dynstr, dynstr_size, rd32(aux));
			const char *ver;
			if (parse_glibc_name(name, &ver) && (*r_max == NULL || vercmp(ver, *r_max) > 0))
				*r_max = ver;
			uint32_t vda_next = rd32(aux + 4);
			if (vda_next == 0)
				break;
			aux += vda_next;
		}
		if (vd_next == 0)
			break;
		p += vd_next;
	}
}

int main(int argc, char *argv[])
{
	if (argc != 2)
	{
		fprintf(stderr, "usage: %s <binary>\n", argv[0]);
		return 2;
	}

	FILE *f = fopen(argv[1], "rb");
	if (f == NULL)
	{
		fprintf(stderr, "%s: cannot open\n", argv[1]);
		return 2;
	}
	fseek(f, 0, SEEK_END);
	g_size = (size_t)ftell(f);
	fseek(f, 0, SEEK_SET);
	g_data = malloc(g_size);
	if (g_data == NULL || fread(g_data, 1, g_size, f) != g_size)
	{
		fprintf(stderr, "%s: cannot read\n", argv[1]);
		fclose(f);
		return 2;
	}
	fclose(f);

	if (g_size < 64 || memcmp(g_data, "\x7f""ELF", 4) != 0)
	{
		fprintf(stderr, "%s: not an ELF file\n", argv[1]);
		return 2;
	}
	g_is64 = (g_data[4] == 2);          /* ELFCLASS64 */
	g_bigend = (g_data[5] == 2);        /* ELFDATA2MSB */
	if (g_data[4] != 1 && g_data[4] != 2)
	{
		fprintf(stderr, "%s: bad ELF class\n", argv[1]);
		return 2;
	}

	uint64_t shoff, shentsize, shnum;
	if (g_is64)
	{
		shoff = rd64(g_data + 0x28);
		shentsize = rd16(g_data + 0x3a);
		shnum = rd16(g_data + 0x3c);
	}
	else
	{
		shoff = rd32(g_data + 0x20);
		shentsize = rd16(g_data + 0x2e);
		shnum = rd16(g_data + 0x30);
	}
	if (shnum == 0 || shentsize == 0 || shoff >= g_size)
	{
		/* No section headers (e.g. fully static stripped) — no dynamic reqs */
		puts("false");
		return 1;
	}

	const char *maxver = NULL;
	for (uint64_t i = 0; i < shnum; i++)
	{
		const uint8_t *sh = g_data + shoff + i * shentsize;
		if (sh + shentsize > g_data + g_size)
			break;
		uint32_t sh_type, sh_link;
		uint64_t sh_offset, sh_size;
		if (g_is64)
		{
			sh_type = rd32(sh + 4);
			sh_offset = rd64(sh + 24);
			sh_size = rd64(sh + 32);
			sh_link = rd32(sh + 40);
		}
		else
		{
			sh_type = rd32(sh + 4);
			sh_offset = rd32(sh + 16);
			sh_size = rd32(sh + 20);
			sh_link = rd32(sh + 24);
		}
		if (sh_type != SHT_GNU_VERNEED && sh_type != SHT_GNU_VERDEF)
			continue;
		if (sh_link >= shnum || sh_offset + sh_size > g_size)
			continue;

		/* sh_link points at the string table for the names */
		const uint8_t *lsh = g_data + shoff + sh_link * shentsize;
		uint64_t d_off = g_is64 ? rd64(lsh + 24) : rd32(lsh + 16);
		uint64_t d_size = g_is64 ? rd64(lsh + 32) : rd32(lsh + 20);
		if (d_off + d_size > g_size)
			continue;

		if (sh_type == SHT_GNU_VERNEED)
			scan_verneed(sh_offset, sh_size, sh_link, g_data + d_off, d_size, &maxver);
		else
			scan_verdef(sh_offset, sh_size, g_data + d_off, d_size, &maxver);
	}

	if (maxver == NULL)
	{
		puts("false");
		return 1;
	}
	printf("%s\n", maxver);
	return 0;
}
