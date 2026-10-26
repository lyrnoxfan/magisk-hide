#include <cassert>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <string>
#include <thread>
#include <chrono>
#include <vector>
#include <algorithm>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>
static int checks=0;
#define CHECK(x) do{checks++;if(!(x)){fprintf(stderr,"FAIL line %d: %s errno=%d\n",__LINE__,#x,errno);exit(1);}}while(0)
bool has(DIR*d,const char*n){if(!d)return false;bool found=false;while(auto*e=readdir(d))if(!strcmp(e->d_name,n))found=true;closedir(d);return found;}
int main(int argc,char**argv){
 if(argc!=3)return 2;std::string base=argv[1],secret=base+"/secret",file=secret+"/data.txt",other=base+"/secret-sibling/data.txt",link=base+"/alias";
 using Config=void(*)(const char*,int);auto config=reinterpret_cast<Config>(dlsym(RTLD_DEFAULT,"fh_test_configure"));CHECK(config);
 bool selected=!strcmp(argv[2],"selected");std::string unrelated=base+"/../unrelated/data.txt";int fd=open(base.c_str(),O_RDONLY|O_DIRECTORY);CHECK(fd>=0);
 int already=open(file.c_str(),O_RDONLY);CHECK(already>=0);
 using Metric=long(*)();using Reset=void(*)();auto metric=reinterpret_cast<Metric>(dlsym(RTLD_DEFAULT,"fh_test_resolution_calls"));auto reset=reinterpret_cast<Reset>(dlsym(RTLD_DEFAULT,"fh_test_reset_resolution_calls"));CHECK(metric&&reset);
 config(selected?secret.c_str():"",1);
 // Warm before timing; collect five batches to avoid making process startup a false result.
 reset();struct stat warm;for(int i=0;i<1000;i++)CHECK(stat(unrelated.c_str(),&warm)==0);CHECK(metric()==0);
 std::vector<double> micros;for(int batch=0;batch<5;batch++){auto t0=std::chrono::steady_clock::now();for(int i=0;i<2000;i++)CHECK(stat(unrelated.c_str(),&warm)==0);auto elapsed=std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now()-t0).count();micros.push_back(elapsed/2000000.0);}
 CHECK(metric()==0);std::sort(micros.begin(),micros.end());fprintf(stderr,"perf: warm median %.1f us/op over 5x2000 unrelated stat calls; canonicalizations=%ld\n",micros[micros.size()/2],metric());
 struct stat st;int f;
 CHECK((access(file.c_str(),F_OK)==0)==!selected);
 CHECK((stat(file.c_str(),&st)==0)==!selected);
 CHECK((lstat(file.c_str(),&st)==0)==!selected);
 CHECK((faccessat(fd,"secret/data.txt",F_OK,0)==0)==!selected);
 CHECK((fstatat(fd,"secret/data.txt",&st,0)==0)==!selected);
 f=open(file.c_str(),O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 f=open64(file.c_str(),O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 f=openat(fd,"secret/../secret/data.txt",O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 auto fortified=reinterpret_cast<int(*)(const char*,int)>(dlsym(RTLD_DEFAULT,"__open_2"));CHECK(fortified);f=fortified(file.c_str(),O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 auto fortifiedAt=reinterpret_cast<int(*)(int,const char*,int)>(dlsym(RTLD_DEFAULT,"__openat_2"));CHECK(fortifiedAt);f=fortifiedAt(fd,"secret/data.txt",O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 FILE*stream=fopen(file.c_str(),"r");CHECK((stream!=nullptr)==!selected);if(stream)fclose(stream);
 CHECK(has(opendir(base.c_str()),"secret")==!selected);
 DIR*hidden=opendir(secret.c_str());CHECK((hidden!=nullptr)==!selected);if(hidden)closedir(hidden);
 f=open(other.c_str(),O_RDONLY);CHECK(f>=0);close(f);
 f=open((link+"/data.txt").c_str(),O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 CHECK(chdir(base.c_str())==0);f=open("secret/data.txt",O_RDONLY);CHECK((f>=0)==!selected);if(f>=0)close(f);
 // Explicit documented boundaries: an already opened fd and raw syscall remain visible.
 char byte=0;CHECK(read(already,&byte,1)==1&&byte=='p');close(already);
 f=static_cast<int>(syscall(SYS_openat,fd,"secret/data.txt",O_RDONLY,0));CHECK(f>=0);close(f);
 if(selected){errno=0;f=open(file.c_str(),O_WRONLY|O_TRUNC);CHECK(f<0&&errno==ENOENT);f=open((secret+"/new.txt").c_str(),O_CREAT|O_WRONLY,0600);CHECK(f<0&&errno==ENOENT);}
 config("",1);f=open(file.c_str(),O_RDONLY);CHECK(f>=0);char buf[16]={};CHECK(read(f,buf,15)==7&&!strcmp(buf,"private"));close(f);
 // Exact-file mode does not hide its directory or prefix siblings.
 config(file.c_str(),0);CHECK(access(file.c_str(),F_OK)==-1);CHECK(access(secret.c_str(),F_OK)==0);CHECK(has(opendir(secret.c_str()),"data.txt")==false);CHECK(access(other.c_str(),F_OK)==0);
 config("",1);CHECK(has(opendir(secret.c_str()),"data.txt"));
 for(int round=0;round<100;round++) {config(secret.c_str(),1);f=openat(fd,"./secret//data.txt",O_RDONLY);CHECK(f<0);config("",1);f=openat(fd,"secret/data.txt",O_RDONLY);CHECK(f>=0);close(f);}
 // Concurrent readers + atomic rule replacement, no crashes/deadlock or real-file mutations.
 std::vector<std::thread>threads;for(int i=0;i<4;i++)threads.emplace_back([&](){for(int j=0;j<200;j++){int n=open(file.c_str(),O_RDONLY);if(n>=0)close(n);}});
 for(int j=0;j<200;j++)config((j%2)?secret.c_str():"",1);for(auto&t:threads)t.join();config("",1);
 close(fd);printf("%s: %d checks + 800 concurrent reads + 200 config swaps PASS\n",argv[2],checks);
}
