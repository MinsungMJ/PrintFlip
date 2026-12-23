#include <gutenprint/gutenprint.h>
#include <stdio.h>
#include <string.h>
static int W=4792,H=6817;
static void noop(stp_image_t*i){(void)i;}
static int w(stp_image_t*i){(void)i;return W;}
static int h(stp_image_t*i){(void)i;return H;}
static const char*nm(stp_image_t*i){(void)i;return "probe";}
static FILE*fi;static stp_image_status_t row(stp_image_t*i,unsigned char*d,size_t n,int r){(void)i;(void)n;
 if(fseek(fi,(long)r*W*3,SEEK_SET)||fread(d,1,W*3,fi)!=(size_t)W*3)return STP_IMAGE_STATUS_ABORT;return STP_IMAGE_STATUS_OK;}
static void out(void*f,const char*b,size_t n){fwrite(b,1,n,(FILE*)f);}
static void err(void*f,const char*b,size_t n){(void)f;fwrite(b,1,n,stderr);}
int main(int c,char**a){(void)c;fi=fopen(a[3],"rb");if(!fi)return 9;stp_init();const stp_printer_t*p=stp_get_printer_by_driver(a[1]);
 if(!p){fprintf(stderr,"no printer %s\n",a[1]);return 2;}
 stp_vars_t*v=stp_vars_create();stp_set_printer_defaults(v,p);
 stp_set_string_parameter(v,"PageSize","A4");stp_set_string_parameter(v,"MediaType","Plain");
 stp_set_string_parameter(v,"Resolution",a[2]);stp_set_string_parameter(v,"InputImageType","RGB");
 stp_set_string_parameter(v,"ChannelBitDepth","8");
 stp_set_string_parameter(v,"JobMode","Job");stp_set_outfunc(v,out);stp_set_outdata(v,stdout);stp_set_errfunc(v,err);stp_set_errdata(v,stderr);
 stp_dimension_t l,r,b,t;stp_get_imageable_area(v,&l,&r,&b,&t);
 fprintf(stderr,"%s | %s | imageable L%.1f R%.1f T%.1f B%.1f pt\n",a[1],stp_printer_get_long_name(p),l,r,t,b);
 stp_set_left(v,l);stp_set_top(v,t);stp_set_width(v,r-l);stp_set_height(v,b-t);
 stp_image_t im={noop,noop,w,h,row,nm,noop,NULL};
 if(!stp_verify(v)){fprintf(stderr,"verify failed\n");return 3;}
 stp_start_job(v,&im);int rc=stp_print(v,&im);stp_end_job(v,&im);fprintf(stderr,"stp_print=%d\n",rc);return rc==1?0:4;}
