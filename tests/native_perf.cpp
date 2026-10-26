#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <dlfcn.h>
#include <sys/stat.h>
#include <vector>
int main(int argc,char**argv){
 if(argc!=2)return 2;
 auto configure=(void(*)(const char*,int))dlsym(RTLD_DEFAULT,"fh_test_configure");
 auto metric=(long(*)())dlsym(RTLD_DEFAULT,"fh_test_resolution_calls");
 auto reset=(void(*)())dlsym(RTLD_DEFAULT,"fh_test_reset_resolution_calls");
 if(!configure||!metric||!reset)return 3;
 configure(argv[1],1);struct stat st;
 for(int i=0;i<1000;i++)if(stat("/proc/self/stat",&st))return 4;
 reset();std::vector<double> samples;
 for(int batch=0;batch<7;batch++){auto begin=std::chrono::steady_clock::now();for(int i=0;i<5000;i++)if(stat("/proc/self/stat",&st))return 5;samples.push_back(std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-begin).count()/5000);}
 std::sort(samples.begin(),samples.end());printf("median_us=%.3f canonicalizations=%ld probes=35000\n",samples[3],metric());
 if(metric()!=0)return 6;
}
