import Foundation

final class Grammar {
    private let path: String
    private let labels: [String]
    private let bytes: [Int64]
    private var ranks = [Int64:(Int,Int64)]()
    private var verbs = [String:String]()
    private let token = try! NSRegularExpression(pattern: #"\p{L}[\p{L}\p{M}]*|\p{N}+|[^\s]"#)
    private let protected = try! NSRegularExpression(pattern: #"(?i)(?:https?://|www\.|\S+@\S+|[`_{}=<>/]|\b\S*\d\S*)"#)
    init() throws {
        guard let root=Bundle.main.resourceURL else { throw Failure("Missing grammar resources.") }
        path=root.appendingPathComponent("gector-int8.onnx").path
        func lines(_ file:String) throws -> [String] {
            try String(contentsOf:root.appendingPathComponent(file),encoding:.utf8).components(separatedBy:.newlines).filter { !$0.isEmpty }
        }
        labels=try lines("labels.txt")
        let table=try lines("bpe.txt")
        bytes=table[0].split(separator:" ").compactMap { Int64($0) }
        guard bytes.count==256, labels.count>=5001, labels[1]=="$KEEP" else {throw Failure("Invalid grammar tables. Bytes \(bytes.count), labels \(labels.count).")}
        for (rank,line) in table.dropFirst().enumerated() {
            let f=line.split(separator:" ").compactMap { Int64($0) }
            if f.count==3 { ranks[f[0]*65536+f[1]]=(rank,f[2]) }
        }
        for line in try lines("verb-form-vocab.txt") {
            let f=line.split(separator:":")
            if f.count != 2 {continue}
            let forms=f[0].split(separator:"_")
            if forms.count==2 {
                let key=String(forms[0])+"_"+String(f[1])
                if verbs[key]==nil {verbs[key]=String(forms[1])}
            }
        }
    }
    private func encode(_ word:String) -> [Int64] {
        var ids=[bytes[32]] + word.utf8.map { bytes[Int($0)] }
        while ids.count>1 {
            var best=Int.max, pos=0, merged:Int64=0
            for i in 1..<ids.count {
                if let (rank,id)=ranks[ids[i-1]*65536+ids[i]], rank<best {
                    best=rank; pos=i; merged=id
                }
            }
            if pos==0 { break }
            ids[pos-1]=merged; ids.remove(at:pos)
        }
        return ids
    }
    private func transform(_ word:String,_ label:String) -> String {
        switch label {
        case "$DELETE": return ""
        case "$TRANSFORM_CASE_CAPITAL": return word.prefix(1).uppercased()+word.dropFirst().lowercased()
        case "$TRANSFORM_CASE_UPPER": return word.uppercased()
        case "$TRANSFORM_CASE_LOWER": return word.lowercased()
        case "$TRANSFORM_AGREEMENT_PLURAL": return word+"s"
        case "$TRANSFORM_AGREEMENT_SINGULAR": return word.hasSuffix("s") ? String(word.dropLast()) : word
        default:
            if label.hasPrefix("$REPLACE_") {return String(label.dropFirst(9))}
            if label.hasPrefix("$TRANSFORM_VERB_") {
                let key=word.lowercased()+"_"+label.dropFirst("$TRANSFORM_VERB_".count)
                if let v=verbs[String(key)] {
                    return word.first?.isUppercase==true ? v.prefix(1).uppercased()+String(v.dropFirst()) : v
                }
            }
            return word
        }
    }
    private func pass(_ sentence:String) throws -> String {
        let ranges=token.matches(in:sentence,range:NSRange(sentence.startIndex...,in:sentence)).compactMap { Range($0.range,in:sentence) }
        if ranges.isEmpty {return sentence}
        var ids:[Int64]=[0,50265], starts=[1], words=[""], gaps=[""]
        var cursor=sentence.startIndex
        for r in ranges {
            let word=String(sentence[r])
            guard word.utf8.count<=128 else {throw Failure("Please split long words before checking grammar.")}
            gaps.append(String(sentence[cursor..<r.lowerBound]))
            words.append(word); starts.append(ids.count); ids+=encode(word)
            cursor=r.upperBound
        }
        ids.append(2)
        guard ids.count<=512 else {throw Failure("Please split long sentences before checking grammar.")}
        var tags=[Int32](repeating:1,count:ids.count)
        if let err=predict_edits(path,ids,Int32(ids.count),&tags) {throw Failure(String(cString:err))}
        var out="", join:String?
        for i in words.indices {
            let label=labels[Int(tags[starts[i]])]
            var gap=join ?? gaps[i]; join=nil
            var word=transform(words[i],label)
            // A predicted form of "be" can fix agreement while changing tense.
            // Preserve the input tense for an adjacent personal pronoun.
            if i>1 && word != words[i] {
                let original=words[i].lowercased()
                let present=["am","is","are"], past=["was","were"]
                let pronoun=words[i-1].lowercased()
                if (present+past).contains(word.lowercased()) &&
                    (present+past).contains(original) &&
                    ["i","you","he","she","it","we","they"].contains(pronoun) {
                    let singular=["he","she","it"].contains(pronoun)
                    if present.contains(original) {
                        word=pronoun=="i" ? "am" : (singular ? "is" : "are")
                    } else {
                        word=(singular || pronoun=="i") ? "was" : "were"
                    }
                }
            }
            if !word.isEmpty {
                if out.isEmpty && i>1 {gap=gaps[1]}
                if i==1 && !out.isEmpty {gap=" "}
                out+=gap+word
            }
            if label.hasPrefix("$APPEND_") {
                let added=String(label.dropFirst(8))
                if !out.isEmpty && ![".",",","?","!",":",";","'s","n't"].contains(added) {out+=" "}
                out+=added
            }
            if label=="$MERGE_SPACE" {join=""}
            if label=="$MERGE_HYPHEN" {join="-"}
        }
        return out.isEmpty ? sentence : out+String(sentence[cursor...])
    }
    func edit(_ text:String) throws -> String {
        if text.isEmpty { _=try pass("Hello."); return "" }
        var output="", fenced=false
        for line in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}).enumerated() {
            if line.offset>0 {output+=text[text.index(before:line.element.startIndex)...].prefix(1)}
            let s=String(line.element)
            if s.contains("```") { fenced.toggle(); output+=s; continue }
            if fenced || protected.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) != nil {output+=s;continue}
            var error:Error?
            var last=s.startIndex
            s.enumerateSubstrings(in:s.startIndex...,options:.bySentences) { _,range,_,stop in
                output+=String(s[last..<range.lowerBound])
                let original=String(s[range])
                do {
                    let first=try self.pass(original)
                    output += first==original ? first : try self.pass(first)
                } catch let failure { error=failure; stop=true }
                last=range.upperBound
            }
            if let error {throw error}
            output+=String(s[last...])
        }
        return output
    }
}
