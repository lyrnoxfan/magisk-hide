#include <jni.h>
#include <fcntl.h>
#include <dirent.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <sys/stat.h>
#include <string>
extern "C" JNIEXPORT jstring JNICALL Java_io_github_lyrnoxfan_fhfixture_ProbeActivity_probe(JNIEnv*e,jclass,jstring path){
 const char*p=e->GetStringUTFChars(path,nullptr);std::string out;struct stat s;
 out+="native stat="+std::to_string(stat(p,&s))+"\n";
 int f=open(p,O_RDONLY);out+="native open="+std::to_string(f>=0)+"\n";if(f>=0)close(f);
 int direct=static_cast<int>(syscall(SYS_openat,AT_FDCWD,p,O_RDONLY,0));out+="direct syscall open (unsupported)="+std::to_string(direct>=0)+"\n";if(direct>=0)close(direct);
 e->ReleaseStringUTFChars(path,p);return e->NewStringUTF(out.c_str());
}
