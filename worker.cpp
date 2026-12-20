#include "llama.h"
#include "prompt.hpp"
#include <iostream>
#include <iterator>
#include <vector>
#include <algorithm>
// One process per request. No prompt arguments, history, sockets or cache files.
int main(int argc, char **argv) {
    if(argc!=5) return 2;
    const bool cpu = std::string(argv[4])=="cpu";
    std::string input((std::istreambuf_iterator<char>(std::cin)), std::istreambuf_iterator<char>());
    std::string p;
    try { p=prompt(input,argv[2],argv[3]); } catch(...) { return 3; }
    llama_backend_init();
    auto mp=llama_model_default_params();
    mp.n_gpu_layers=cpu ? 0 : 99;
    auto model=llama_model_load_from_file(argv[1],mp);
    if(!model) return 4;
    auto vocab=llama_model_get_vocab(model);
    std::vector<llama_token> ids(p.size()+32);
    int n=llama_tokenize(vocab,p.data(),(int)p.size(),ids.data(),(int)ids.size(),false,true);
    if(n<=0 || n>1850) return 3;
    auto cp=llama_context_default_params();
    cp.n_ctx=4096; cp.n_batch=512;
    if(cpu) {
        cp.offload_kqv=false;
        cp.op_offload=false;
    }
    auto ctx=llama_init_from_model(model,cp);
    if(!ctx) return 4;
    for(int i=0;i<n;i+=512)
        if(llama_decode(ctx,llama_batch_get_one(ids.data()+i,std::min(n-i,512)))) return 5;
    auto sampler=llama_sampler_init_greedy();
    std::string result;
    for(int i=0;i<std::min(n+384,4096-n);i++) {
        auto id=llama_sampler_sample(sampler,ctx,-1);
        if(llama_vocab_is_eog(vocab,id)) {
            if(result.empty()) return 6;
            std::cout<<result<<std::flush;
            llama_sampler_free(sampler); llama_free(ctx); llama_model_free(model);
            llama_backend_free(); return 0;
        }
        char buf[2048];
        int len=llama_token_to_piece(vocab,id,buf,sizeof(buf),0,false);
        if(len<0) return 5;
        result.append(buf,len);
        if(llama_decode(ctx,llama_batch_get_one(&id,1))) return 5;
    }
    return 6; // Never apply truncated text.
}
