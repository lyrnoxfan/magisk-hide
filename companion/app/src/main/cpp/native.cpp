#include <atomic>
#include <cerrno>
#include <cstdarg>
#include <cstring>
#include <cstdlib>
#include <cstdio>
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <vector>
#include <unordered_map>
#include <sys/stat.h>
#include <unistd.h>
#ifndef FH_HOST
#include <jni.h>
#include <android/log.h>
#endif

namespace {
struct Rule { std::string path; bool directory; };
std::shared_ptr<const std::vector<Rule>> snapshot=std::make_shared<const std::vector<Rule>>();
thread_local bool inside=false;
std::atomic<long> hits{0};
std::atomic<long> resolution_calls{0};
int installed=0;
std::mutex dirs_mutex;
std::unordered_map<DIR*,std::string> dir_paths;
std::string normalize(const std::string& path) {
 if(path.empty()||path[0]!='/')return "";
 std::vector<std::string> parts;size_t start=1;
 while(start<=path.size()){size_t end=path.find('/',start);if(end==std::string::npos)end=path.size();auto part=path.substr(start,end-start);if(part==".."){if(!parts.empty())parts.pop_back();}else if(!part.empty()&&part!=".")parts.push_back(part);start=end+1;}
 std::string out;for(const auto& part:parts)out+="/"+part;if(out.empty())out="/";
 if(out=="/sdcard"||out.rfind("/sdcard/",0)==0)out="/storage/emulated/0"+out.substr(7);
 if(out=="/storage/self/primary"||out.rfind("/storage/self/primary/",0)==0)out="/storage/emulated/0"+out.substr(21);
 std::vector<std::string> seg;size_t at=1;while(at<=out.size()){size_t end=out.find('/',at);if(end==std::string::npos)end=out.size();if(end>at)seg.push_back(out.substr(at,end-at));at=end+1;}
 auto suffix=[&](size_t from){std::string tail;for(size_t i=from;i<seg.size();++i)tail+="/"+seg[i];return tail;};
 if(seg.size()>=4&&seg[0]=="mnt"&&seg[1]=="user"&&seg[3]=="primary")out="/storage/emulated/"+seg[2]+suffix(4);
 else if(seg.size()>=5&&seg[0]=="mnt"&&seg[1]=="runtime"&&(seg[2]=="default"||seg[2]=="read"||seg[2]=="write")&&seg[3]=="emulated")out="/storage/emulated/"+seg[4]+suffix(5);
 else if(seg.size()>=5&&seg[0]=="mnt"&&seg[1]=="pass_through"&&seg[3]=="emulated")out="/storage/emulated/"+seg[4]+suffix(5);
 else if(seg.size()>=3&&seg[0]=="data"&&seg[1]=="media")out="/storage/emulated/"+seg[2]+suffix(3);
 return out;
}
bool matchesNormalized(const std::vector<Rule>& rules,const std::string& p){for(const auto&r:rules)if(p==r.path||(r.directory&&p.size()>r.path.size()&&p.compare(0,r.path.size(),r.path)==0&&p[r.path.size()]=='/'))return true;return false;}
bool matches(const std::vector<Rule>& rules,const std::string& raw){return matchesNormalized(rules,normalize(raw));}
bool mayMatch(const std::vector<Rule>& rules,const std::string& raw){
 if(rules.empty()||raw.empty()||raw[0]!='/')return false;
 // Preserve symlink checks throughout supported storage roots, not private app/system trees.
 if(raw.rfind("/storage/",0)==0||raw=="/sdcard"||raw.rfind("/sdcard/",0)==0||raw.rfind("/mnt/user/",0)==0||raw.rfind("/mnt/runtime/",0)==0||raw.rfind("/mnt/pass_through/",0)==0||raw.rfind("/data/media/",0)==0||raw.rfind("/data/local/tmp/",0)==0)return true;
#ifdef FH_HOST
 // Host fixtures use mktemp paths, which Android's rule validator never admits.
 auto p=normalize(raw);for(const auto&r:rules){auto parent=r.path.substr(0,r.path.find_last_of('/'));if(p==parent||p.rfind(parent+"/",0)==0||r.path.rfind(p+"/",0)==0)return true;}
#endif
 return false;
}
std::string fdPath(int fd){char name[64],buf[4097];snprintf(name,sizeof(name),"/proc/self/fd/%d",fd);ssize_t n=readlink(name,buf,sizeof(buf)-1);return n>0?std::string(buf,static_cast<size_t>(n)):"";}
std::string absolute(int fd,const char* p){if(!p||!*p)return "";if(p[0]=='/')return p;char cwd[4097];std::string base=fd==AT_FDCWD?(getcwd(cwd,sizeof(cwd))?cwd:""):fdPath(fd);return base.empty()?"":base+"/"+p;}
bool hidden(int fd,const char* path){
 if(inside||!path)return false;auto current=std::atomic_load(&snapshot);if(current->empty())return false;
 int saved=errno;inside=true;bool result=false;
 auto full=absolute(fd,path);
 // Most calls target private app/system paths. Reject those before allocating path
 // components or asking the filesystem to canonicalize anything.
 if(!full.empty()&&mayMatch(*current,full)){
  result=matches(*current,full);
  if(!result){char resolved[4097];resolution_calls.fetch_add(1);if(realpath(full.c_str(),resolved))result=matches(*current,resolved);}
 }
 inside=false;errno=saved;if(result && hits.fetch_add(1)==0){
#ifndef FH_HOST
 __android_log_print(ANDROID_LOG_INFO,"FolderHideNative","first native file-view interception");
#endif
 }return result;
}
using Open=int(*)(const char*,int,...);using OpenAt=int(*)(int,const char*,int,...);
Open orig_open=nullptr,orig_open64=nullptr;OpenAt orig_openat=nullptr,orig_openat64=nullptr;
int(*orig_open2)(const char*,int)=nullptr;
int(*orig_openat2)(int,const char*,int)=nullptr;
FILE*(*orig_fopen)(const char*,const char*)=nullptr;
int(*orig_access)(const char*,int)=nullptr;
int(*orig_faccessat)(int,const char*,int,int)=nullptr;
int(*orig_stat)(const char*,struct stat*)=nullptr;
int(*orig_lstat)(const char*,struct stat*)=nullptr;
int(*orig_fstatat)(int,const char*,struct stat*,int)=nullptr;
DIR*(*orig_opendir)(const char*)=nullptr;
struct dirent*(*orig_readdir)(DIR*)=nullptr;
struct dirent64*(*orig_readdir64)(DIR*)=nullptr;
int(*orig_closedir)(DIR*)=nullptr;
bool needsMode(int flags){return (flags&O_CREAT)!=0
#ifdef O_TMPFILE
 || (flags&O_TMPFILE)==O_TMPFILE
#endif
 ;}
#define FH_OPEN(NAME,ORIG) int NAME(const char*p,int f,...){mode_t mode=0;if(needsMode(f)){va_list a;va_start(a,f);mode=static_cast<mode_t>(va_arg(a,int));va_end(a);}if(hidden(AT_FDCWD,p)){errno=ENOENT;return -1;}return ORIG(p,f,mode);}
#define FH_OPENAT(NAME,ORIG) int NAME(int fd,const char*p,int f,...){mode_t mode=0;if(needsMode(f)){va_list a;va_start(a,f);mode=static_cast<mode_t>(va_arg(a,int));va_end(a);}if(hidden(fd,p)){errno=ENOENT;return -1;}return ORIG(fd,p,f,mode);}
FH_OPEN(h_open,orig_open)
FH_OPEN(h_open64,orig_open64)
FH_OPENAT(h_openat,orig_openat)
FH_OPENAT(h_openat64,orig_openat64)
int h_open2(const char*p,int flags){if(hidden(AT_FDCWD,p)){errno=ENOENT;return -1;}return orig_open2(p,flags);}
int h_openat2(int fd,const char*p,int flags){if(hidden(fd,p)){errno=ENOENT;return -1;}return orig_openat2(fd,p,flags);}
FILE* h_fopen(const char*p,const char*m){if(hidden(AT_FDCWD,p)){errno=ENOENT;return nullptr;}return orig_fopen(p,m);}
int h_access(const char*p,int m){if(hidden(AT_FDCWD,p)){errno=ENOENT;return -1;}return orig_access(p,m);}
int h_faccessat(int fd,const char*p,int m,int f){if(hidden(fd,p)){errno=ENOENT;return -1;}return orig_faccessat(fd,p,m,f);}
int h_stat(const char*p,struct stat*s){if(hidden(AT_FDCWD,p)){errno=ENOENT;return -1;}return orig_stat(p,s);}
int h_lstat(const char*p,struct stat*s){if(hidden(AT_FDCWD,p)){errno=ENOENT;return -1;}return orig_lstat(p,s);}
int h_fstatat(int fd,const char*p,struct stat*s,int f){if(hidden(fd,p)){errno=ENOENT;return -1;}return orig_fstatat(fd,p,s,f);}
DIR* h_opendir(const char*p){if(inside)return orig_opendir(p);if(hidden(AT_FDCWD,p)){errno=ENOENT;return nullptr;}DIR*d=orig_opendir(p);if(d&&!std::atomic_load(&snapshot)->empty()){int saved=errno;inside=true;auto base=absolute(AT_FDCWD,p);char resolved[4097];if(!base.empty()){resolution_calls.fetch_add(1);if(realpath(base.c_str(),resolved)){std::lock_guard<std::mutex> lock(dirs_mutex);dir_paths[d]=normalize(resolved);}}inside=false;errno=saved;}return d;}
std::string childPath(DIR*d,const char*name){std::lock_guard<std::mutex> lock(dirs_mutex);auto it=dir_paths.find(d);return it==dir_paths.end()?std::string():it->second+"/"+name;}
struct dirent* h_readdir(DIR*d){if(inside||std::atomic_load(&snapshot)->empty())return orig_readdir(d);struct dirent*e;while((e=orig_readdir(d))){if(!strcmp(e->d_name,".")||!strcmp(e->d_name,".."))break;auto base=childPath(d,e->d_name);if(base.empty() || e->d_type==DT_LNK || e->d_type==DT_UNKNOWN ? !hidden(dirfd(d),e->d_name):!matchesNormalized(*std::atomic_load(&snapshot),base))break;}if(!e){std::lock_guard<std::mutex> lock(dirs_mutex);dir_paths.erase(d);}return e;}
struct dirent64* h_readdir64(DIR*d){if(inside||std::atomic_load(&snapshot)->empty())return orig_readdir64(d);struct dirent64*e;while((e=orig_readdir64(d))){if(!strcmp(e->d_name,".")||!strcmp(e->d_name,".."))break;auto base=childPath(d,e->d_name);if(base.empty() || e->d_type==DT_LNK || e->d_type==DT_UNKNOWN ? !hidden(dirfd(d),e->d_name):!matchesNormalized(*std::atomic_load(&snapshot),base))break;}if(!e){std::lock_guard<std::mutex> lock(dirs_mutex);dir_paths.erase(d);}return e;}
int h_closedir(DIR*d){{std::lock_guard<std::mutex> lock(dirs_mutex);dir_paths.erase(d);}return orig_closedir(d);}
using Hook=int(*)(void*,void*,void**);
[[maybe_unused]] void install(Hook hook){
 std::set<void*> addresses;
 #define INSTALL(SYM,FN,ORIG) {void*target=dlsym(RTLD_DEFAULT,SYM);if(target&&addresses.insert(target).second&&hook(target,reinterpret_cast<void*>(FN),reinterpret_cast<void**>(&ORIG))==0)installed++;}
 INSTALL("open",h_open,orig_open);INSTALL("open64",h_open64,orig_open64);
 INSTALL("openat",h_openat,orig_openat);INSTALL("openat64",h_openat64,orig_openat64);
 INSTALL("__open_2",h_open2,orig_open2);INSTALL("__openat_2",h_openat2,orig_openat2);
 INSTALL("fopen",h_fopen,orig_fopen);INSTALL("access",h_access,orig_access);INSTALL("faccessat",h_faccessat,orig_faccessat);
 INSTALL("stat",h_stat,orig_stat);INSTALL("lstat",h_lstat,orig_lstat);INSTALL("fstatat",h_fstatat,orig_fstatat);
 INSTALL("opendir",h_opendir,orig_opendir);INSTALL("readdir",h_readdir,orig_readdir);INSTALL("readdir64",h_readdir64,orig_readdir64);INSTALL("closedir",h_closedir,orig_closedir);
 #undef INSTALL
}
}
#ifndef FH_HOST
struct NativeAPIEntries{uint32_t version;Hook hook_func;int(*unhook_func)(void*);};
using OnLoaded=void(*)(const char*,void*);
extern "C" __attribute__((visibility("default"),used)) OnLoaded native_init(const NativeAPIEntries*e){if(e&&e->hook_func)install(e->hook_func);return nullptr;}
extern "C" JNIEXPORT jint JNICALL Java_io_github_lyrnoxfan_folderhide_HookEntry_configureNative(JNIEnv*env,jclass,jobjectArray paths,jbooleanArray dirs){
 jsize n=env->GetArrayLength(paths);if(n>512||env->GetArrayLength(dirs)!=n)return -1;
 std::vector<Rule> rules;for(jsize i=0;i<n;i++){
 auto s=static_cast<jstring>(env->GetObjectArrayElement(paths,i));
 jclass cls=env->FindClass("java/lang/String");jmethodID getBytes=env->GetMethodID(cls,"getBytes","(Ljava/lang/String;)[B");
 jstring utf8=env->NewStringUTF("UTF-8");auto bytes=static_cast<jbyteArray>(env->CallObjectMethod(s,getBytes,utf8));
 if(env->ExceptionCheck()||!bytes)return -1;jsize len=env->GetArrayLength(bytes);std::string path(static_cast<size_t>(len),'\0');env->GetByteArrayRegion(bytes,0,len,reinterpret_cast<jbyte*>(path.data()));
 jboolean directory;env->GetBooleanArrayRegion(dirs,i,1,&directory);rules.push_back({normalize(path),directory==JNI_TRUE});
 env->DeleteLocalRef(bytes);env->DeleteLocalRef(utf8);env->DeleteLocalRef(cls);env->DeleteLocalRef(s);
 }
 std::atomic_store(&snapshot,std::make_shared<const std::vector<Rule>>(std::move(rules)));return installed;
}
extern "C" JNIEXPORT jlong JNICALL Java_io_github_lyrnoxfan_folderhide_HookEntry_nativeHits(JNIEnv*,jclass){return hits.load();}
#else
// Host-only forwarding exports exercise the same wrappers on real files. This is NOT LSPosed hook validation.
extern "C" void fh_test_configure(const char*path,int directory){std::vector<Rule> r;if(path&&*path)r.push_back({normalize(path),directory!=0});std::atomic_store(&snapshot,std::make_shared<const std::vector<Rule>>(std::move(r)));}
extern "C" long fh_test_resolution_calls(){return resolution_calls.load();}
extern "C" void fh_test_reset_resolution_calls(){resolution_calls.store(0);}
#define FORWARD_OPEN(SYM,FN,ORIG) extern "C" int SYM(const char*p,int f,...){if(!ORIG)ORIG=reinterpret_cast<Open>(dlsym(RTLD_NEXT,#SYM));mode_t m=0;if(needsMode(f)){va_list a;va_start(a,f);m=static_cast<mode_t>(va_arg(a,int));va_end(a);}return FN(p,f,m);}
#define FORWARD_OPENAT(SYM,FN,ORIG) extern "C" int SYM(int fd,const char*p,int f,...){if(!ORIG)ORIG=reinterpret_cast<OpenAt>(dlsym(RTLD_NEXT,#SYM));mode_t m=0;if(needsMode(f)){va_list a;va_start(a,f);m=static_cast<mode_t>(va_arg(a,int));va_end(a);}return FN(fd,p,f,m);}
FORWARD_OPEN(open,h_open,orig_open) FORWARD_OPEN(open64,h_open64,orig_open64)
FORWARD_OPENAT(openat,h_openat,orig_openat) FORWARD_OPENAT(openat64,h_openat64,orig_openat64)
#define FORWARD(RET,SYM,FN,ORIG,PARAM,ARGS) extern "C" RET SYM PARAM {if(!ORIG)ORIG=reinterpret_cast<decltype(ORIG)>(dlsym(RTLD_NEXT,#SYM));return FN ARGS;}
FORWARD(int,__open_2,h_open2,orig_open2,(const char*p,int f),(p,f))
FORWARD(int,__openat_2,h_openat2,orig_openat2,(int fd,const char*p,int f),(fd,p,f))
FORWARD(FILE*,fopen,h_fopen,orig_fopen,(const char*p,const char*m),(p,m))
FORWARD(int,access,h_access,orig_access,(const char*p,int m),(p,m))
FORWARD(int,faccessat,h_faccessat,orig_faccessat,(int fd,const char*p,int m,int f),(fd,p,m,f))
FORWARD(int,stat,h_stat,orig_stat,(const char*p,struct stat*s),(p,s))
FORWARD(int,lstat,h_lstat,orig_lstat,(const char*p,struct stat*s),(p,s))
FORWARD(int,fstatat,h_fstatat,orig_fstatat,(int fd,const char*p,struct stat*s,int f),(fd,p,s,f))
FORWARD(DIR*,opendir,h_opendir,orig_opendir,(const char*p),(p))
FORWARD(struct dirent*,readdir,h_readdir,orig_readdir,(DIR*d),(d))
FORWARD(struct dirent64*,readdir64,h_readdir64,orig_readdir64,(DIR*d),(d))
FORWARD(int,closedir,h_closedir,orig_closedir,(DIR*d),(d))
#endif
