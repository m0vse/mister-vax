/* DEC C V5.0, OpenVMS VAX. No privileges or device access required. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <limits.h>

#if UINT_MAX != 4294967295U
#error Requires 32-bit unsigned int
#endif
#define WORDS 65536U
static volatile unsigned int mem[WORDS];
static unsigned char src[4098], dst[4098];
static volatile unsigned int divisor = 317U;
static volatile float fscale = 1.5F;
static volatile double dscale = 1.25;

static int fail(const char *name, unsigned int i,
                unsigned int got, unsigned int want)
{
    printf("FAIL %s at %u: got %08X expected %08X\n",name,i,got,want);
    fflush(stdout);
    return EXIT_FAILURE;
}

int main(void)
{
    unsigned int pass, i, j, x, q, r, a, b, salt;
    volatile float f;
    volatile double d;
    for (pass=1; pass<=10; ++pass) {
        printf("Pass %u/10: integer and shifts\n",pass);
        fflush(stdout);
        x=1U;
        for (i=0; i<100000U; ++i) {
            x=x*1664525U+1013904223U;
            x=(x<<7)|(x>>25);
            q=x/divisor;
            r=x%divisor;
            if (r>=317U || q>UINT_MAX/317U || q*317U+r!=x)
                return fail("division",i,q*317U+r,x);
        }
        if (x!=0xFDAE5F9BU) return fail("integer",pass,x,0xFDAE5F9BU);

        puts("  memory and page crossings");
        fflush(stdout);
        salt=pass*0x9E3779B9U;
        for (i=0; i<WORDS; ++i) mem[i]=i^salt;
        for (i=0; i<WORDS; ++i) {
            j=(i*8193U)&(WORDS-1U);
            a=mem[j];
            if (a!=(j^salt)) return fail("stride",j,a,j^salt);
            mem[j]=~a;
        }
        for (i=WORDS; i>0; --i) {
            j=i-1U;
            a=mem[j];
            if (a!=~(j^salt)) return fail("reverse",j,a,~(j^salt));
        }

        puts("  strings and overlapping moves");
        fflush(stdout);
        for (i=0; i<4096U; ++i) src[i]=(unsigned char)(i+pass);
        for (i=0; i<64U; ++i) {
            memcpy(dst+1,src,4096);
            memmove(dst+2,dst+1,4096);
            if (memcmp(dst+2,src,4096)!=0) return fail("move up",i,1,0);
            memmove(dst,dst+2,4096);
            if (memcmp(dst,src,4096)!=0) return fail("move down",i,1,0);
            dst[4095]^=1;
            if (memcmp(dst,src,4096)==0) return fail("compare",i,0,1);
        }

        puts("  single and double floating point");
        fflush(stdout);
        for (i=1; i<=20000U; ++i) {
            a=i+pass;
            f=(float)a*fscale+0.5F;
            d=(double)a*dscale+0.25;
            b=3U*a+1U;
            if (f*2.0F!=(float)b) return fail("single",i,0,1);
            if (d*4.0!=(double)(5U*a+1U)) return fail("double",i,0,1);
            f=(f-0.5F)/fscale;
            d=(d-0.25)/dscale;
            if (f!=(float)a || d!=(double)a) return fail("FP divide",i,0,1);
        }
        printf("PASS %u\n",pass);
        fflush(stdout);
    }
    puts("CPUTEST: ALL 10 PASSES OK");
    return EXIT_SUCCESS;
}
