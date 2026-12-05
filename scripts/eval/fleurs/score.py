import csv
import json
import re
import sys

rows = {row[1]: row[2] for row in csv.reader(open(sys.argv[1]), delimiter="\t", quoting=csv.QUOTE_NONE)}
results = json.loads(open(sys.argv[2]).read())


def words(text):
    return re.findall(r"[a-z0-9]+(?:[.,:'][a-z0-9]+)*", text.lower().replace("-", " "))


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return row[-1]


errors = total = 0
numbered = numbers_right = 0
fillers = 0
scored = []
for name, result in results.items():
    want, got = rows[name], result["written"]
    ref, hyp = words(want), words(got)
    miss = distance(ref, hyp)
    errors += miss
    total += len(ref)
    fillers += len(re.findall(r"\b(um+|uh+|uhm|erm|hmm+)\b", got.lower()))
    digits = re.findall(r"\d[\d,.:]*\d|\d", want)
    if digits:
        numbered += 1
        numbers_right += all(d.rstrip(".,") in got for d in digits)
    scored.append((miss / max(len(ref), 1), want, got))

print(f"{len(results)} real recordings of {len(set(rows.values()) & {rows[n] for n in results})} sentences")
print(f"word error rate (written form, digits count): {100 * errors / total:.1f}%")
print(f"sentences with numbers written exactly as digits: {numbers_right}/{numbered}")
print(f"filler words left in the text: {fillers}")
print("\nWorst 15:")
for rate, want, got in sorted(scored, reverse=True)[:15]:
    print(f"  {100 * rate:4.0f}% want {want!r}\n        got  {got!r}")
