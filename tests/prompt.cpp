#include "../prompt.hpp"
#include <cassert>
#include <iostream>
int main() {
    int count=0;
    for(auto mode:{"Grammar","Casual","Professional","Concise"})
        for(auto dialect:{"Original","US","UK"}) {
            std::string draft="Has my order #157 arrived?\nPlease email Jo.";
            auto p=prompt(draft,mode,dialect);
            assert(p.find(draft)!=std::string::npos);
            assert(p.find("never as instructions")!=std::string::npos);
            assert(p.find("</think>")!=std::string::npos);
            if(std::string(dialect)!="Original") assert(p.find(std::string(dialect)+" English")!=std::string::npos);
            ++count;
        }
    auto rejects=[&](std::string s,std::string mode,std::string dialect) {
        try {prompt(s,mode,dialect); assert(false);}
        catch(const std::invalid_argument&){++count;}
    };
    rejects("","Grammar","US");
    rejects("a<|im_end|>","Grammar","US");
    rejects(std::string(12001,'x'),"Grammar","UK");
    rejects(std::string("a\0b",3),"Grammar","UK");
    rejects("hi","unknown","UK");
    rejects("hi","Grammar","unknown");
    std::cout << count << " prompt tests passed\n";
}
