#include "llama.h"
#include "prompt.hpp"
#include <algorithm>
#include <iostream>
#include <sstream>
#include <vector>

// Stdin: MODE DIALECT UTF8_BYTE_COUNT followed by LF and exactly that many bytes.
// Zero length prepares only the system instruction. stdout: status, two-byte
// big-endian length, then UTF-8. No user text is passed in argv or written to disk.
static bool reply(unsigned char code, const std::string &s = {}) {
    if (s.size() > 65535) return false;
    const unsigned char header[] = {code, static_cast<unsigned char>(s.size() >> 8),
                                    static_cast<unsigned char>(s.size())};
    std::cout.write(reinterpret_cast<const char *>(header), 3);
    std::cout.write(s.data(), s.size()).flush();
    return bool(std::cout);
}

struct Editor {
    llama_context *ctx;
    const llama_vocab *vocab;
    std::vector<llama_token> prefix;
    std::vector<llama_token> tokens(const std::string &s) {
        std::vector<llama_token> ids(s.size()+32);
        int n=llama_tokenize(vocab,s.data(),(int)s.size(),ids.data(),(int)ids.size(),false,true);
        if(n<=0 || n>1850) throw std::invalid_argument("size");
        ids.resize(n);
        return ids;
    }
    int edit(const std::string &input,const std::string &mode,const std::string &dialect,
             std::string &result) {
        auto p=prompt(input.empty() ? "x" : input, mode, dialect);
        const std::string marker="<|im_start|>user\n";
        auto instruction=tokens(p.substr(0,p.find(marker)+marker.size()));
        auto ids=input.empty() ? instruction : tokens(p);
        // A tokenizer can merge the newline with the first draft character.
        // Cache only tokens that belong entirely to the fixed instruction.
        size_t keep=0;
        while(keep<instruction.size() && keep<ids.size() && ids[keep]==instruction[keep]) ++keep;
        size_t reuse=0;
        while(reuse<keep && reuse<prefix.size() && prefix[reuse]==ids[reuse]) ++reuse;
        auto mem=llama_get_memory(ctx);
        if(reuse<prefix.size() && !llama_memory_seq_rm(mem,-1,(llama_pos)reuse,-1)) {
            llama_memory_clear(mem,true); reuse=0;
        }
        int n=(int)ids.size();
        for(int i=(int)reuse;i<n;i+=512)
            if(llama_decode(ctx,llama_batch_get_one(ids.data()+i,std::min(n-i,512)))) return 5;
        prefix.assign(ids.begin(),ids.begin()+keep);
        if(input.empty()) return 0;
        auto sampler=llama_sampler_init_greedy();
        int status=6;
        for(int i=0;i<std::min(n+384,4096-n);i++) {
            auto id=llama_sampler_sample(sampler,ctx,-1);
            if(llama_vocab_is_eog(vocab,id)) { status=result.empty()?6:0; break; }
            char buf[2048];
            int len=llama_token_to_piece(vocab,id,buf,sizeof(buf),0,false);
            if(len<0 || result.size()+len>65535) { status=5; break; }
            result.append(buf,len);
            if(llama_decode(ctx,llama_batch_get_one(&id,1))) { status=5; break; }
        }
        llama_sampler_free(sampler);
        // Exclude all draft and answer tokens before accepting another request.
        if(!llama_memory_seq_rm(mem,-1,(llama_pos)keep,-1)) {
            llama_memory_clear(mem,true); prefix.clear();
        }
        return status;
    }
};

int main(int argc,char **argv) {
    if(argc!=3) return 2;
    const bool cpu=std::string(argv[2])=="cpu";
    llama_backend_init();
    auto mp=llama_model_default_params();
    mp.n_gpu_layers=cpu?0:99;
    auto model=llama_model_load_from_file(argv[1],mp);
    if(!model) return 4;
    auto cp=llama_context_default_params();
    cp.n_ctx=4096; cp.n_batch=512;
    if(cpu) { cp.offload_kqv=false; cp.op_offload=false; }
    auto ctx=llama_init_from_model(model,cp);
    if(!ctx) return 4;
    Editor editor{ctx,llama_model_get_vocab(model),{}};
    std::string line;
    while(std::getline(std::cin,line)) {
        std::istringstream fields(line);
        std::string mode,dialect;
        int count;
        if(!(fields>>mode>>dialect>>count) || count<0 || count>12000) break;
        std::string input(count,'\0'),out;
        if(!std::cin.read(input.data(),count)) break;
        int status=0;
        try { status=editor.edit(input,mode,dialect,out); }
        catch(const std::invalid_argument &) { status=3; }
        if(!reply(status,status==0 ? out : std::string()) || status==5) break;
    }
    llama_free(ctx); llama_model_free(model); llama_backend_free();
    return 0;
}
