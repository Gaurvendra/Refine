#include "Gector.h"
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

// The editor serializes all calls, keeping one CPU session warm.
extern "C" const char *predict_edits(const char *path, const int64_t *tokens, int count, int32_t *tags) {
    static std::string error;
    try {
        static Ort::Env env(ORT_LOGGING_LEVEL_ERROR, "Refine");
        static Ort::Session session = [&] {
            Ort::SessionOptions opts;
            opts.SetIntraOpNumThreads(3);
            opts.AddConfigEntry("session.intra_op.allow_spinning", "0");
            return Ort::Session(env,path,opts);
        }();
        if (count < 1 || count > 512) return "Invalid sentence length.";
        const auto shape = session.GetInputTypeInfo(0).GetTensorTypeAndShapeInfo().GetShape();
        if (shape.size()!=2) return "Unexpected model input.";
        const int64_t length = shape[1]>0 ? shape[1] : count;
        if (length<count || length>512) return "Please split this sentence.";
        int64_t dims[]={1,length};
        std::vector<int64_t> ids(length,1), mask(length,0);
        std::copy_n(tokens,count,ids.data());
        std::fill_n(mask.data(),count,1);
        auto mem=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
        Ort::Value inputs[]={
            Ort::Value::CreateTensor<int64_t>(mem,ids.data(),length,dims,2),
            Ort::Value::CreateTensor<int64_t>(mem,mask.data(),length,dims,2)
        };
        const char *names[]={"input_ids","attention_mask"};
        const char *out[]={"label_logits","detect_logits"};
        auto result=session.Run(Ort::RunOptions{nullptr},names,inputs,2,out,2);
        if (result[0].GetTensorTypeAndShapeInfo().GetShape()!=std::vector<int64_t>{1,length,5001}
            || result[1].GetTensorTypeAndShapeInfo().GetShape()!=std::vector<int64_t>{1,length,2})
            return "Unexpected GECToR dimensions.";
        const float *labels=result[0].GetTensorData<float>();
        const float *detect=result[1].GetTensorData<float>();
        for (int i=0;i<count;i++) {
            const auto row=labels+i*5001;
            int best=std::max_element(row,row+5001)-row;
            tags[i]=1;
            if (best<2 || detect[2*i+1]<detect[2*i]) continue;
            float total=0;
            for(int j=0;j<5001;j++) total+=std::exp(row[j]-row[best]);
            if(total<=2.5f) tags[i]=best;
        }
        return nullptr;
    } catch (const std::exception &e) { error=e.what(); return error.c_str(); }
}
