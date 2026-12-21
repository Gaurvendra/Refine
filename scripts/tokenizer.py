"""Compile RoBERTa byte vocabulary and merge ranks into integer tables."""
import json,sys
t=json.load(open(sys.argv[1]))
v=t['model']['vocab']
assert any(x['content']=='$START' and x['id']==50265 for x in t['added_tokens'])
visible=set(range(33,127)) | set(range(161,173)) | set(range(174,256))
extra=iter(range(256,512))
print(*(v[chr(b if b in visible else next(extra))] for b in range(256)))
for a,b in t['model']['merges']:
    print(v[a],v[b],v[a+b])
