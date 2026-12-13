"""Compare every retained gameplay row, including graph revisions and variables."""
import gzip, json, sys
from pathlib import Path
from replay import save, sha
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from verify_phase3_regression import first_diff

def read(path):
    data=path.read_bytes()
    if path.suffix==".gz": data=gzip.decompress(data)
    if ".jsonl" in path.name: return [json.loads(line) for line in data.splitlines()]
    return json.loads(data)

def expected_fifth(report):
    # Synthesize the entire expected new report from the 51 original rows.
    # No field from the candidate is used to calculate the expected values.
    from copy import deepcopy
    result=deepcopy(report)
    rows=result["fifth_hit"]["records"]
    assert len(rows)==51
    evidence={}
    changes=[]
    for row in rows:
        step=row["world_step"]
        row.update(attack_instance=f"{row['actor']}/{row['execution']}",aim_target="",manual_target="",reference_target="")
        if row["phase"]=="contact":
            victim=row["target_actor"]
            evidence[victim]={k:row[k] for k in ("outcome","segment","source_execution","target_actor","world_step")}
            hit=dict(source="hero",target=victim,segment="blade")
            kind=row["reason"]
            if kind=="block": hit["blocked"]=True
            settled=dict(kind=kind,settles=kind!="immune")
            if settled["settles"]: settled.update(damage=0,interrupt=False,stamina_cost=0)
            row.update(contact=hit,settlement=settled,main_reaction=False)
        if row["phase"]=="input":
            row["input"]=dict(id=1,intent="attack",order=0,pressed=True,remaining=7-step,sampled_step=1,source_execution=1)
        if row["reason"] in ("hit_check","variable_condition"): row["outcomes"]=deepcopy(evidence)
        if row["reason"]=="hit_check":
            old=["shield","d","e"][step-1]
            assert row["outcome"]==evidence[old]
            changes.append(dict(step=step,before=evidence[old],expected=evidence["a"]))
            row["outcome"]=evidence["a"]
        if row["reason"]=="hit_check" or row["phase"]=="commit":
            row["contributors"]=[k for k,v in evidence.items() if v["outcome"]=="hit"]
        if row["phase"]=="commit": row["motion_target"]=""
    for at,victim,count in [(1,"c",0),(21,"a",3)]:
        duplicate=deepcopy(rows[at])
        for key in ("main_reaction","source_execution","settlement"): del duplicate[key]
        duplicate.update(outcome="duplicate",reason="duplicate",target_actor=victim)
        duplicate["variables"]["counter"]=count
        duplicate["contact"]["target"]=victim
        if victim=="c": duplicate["contact"]["region"]="other"
        rows.insert(at,duplicate)
    return result,changes


def audit(ref,out,historic):
    diffs={}
    metadata={}
    raw={}
    folders=["air/pack","free-air/pack","scenes/air","scenes/mixed","scenes/poses","scenes/motion",
             "rules/phase1","rules/phase4","rules/motion","rules/poses","reuse/host","reuse/pack","reuse/workshop"]
    for name in folders:
        for item in sorted((ref/name).glob("*.json*")):
            if item.name in ("comparison.json","verification.json"): continue
            dest=out/name/item.name
            if not dest.exists():
                diffs[str(item.relative_to(ref))]="missing"
                continue
            before,after=read(item),read(dest)
            if before!=after:
                raw[str(item.relative_to(ref))]=first_diff(before,after,0)
            if name.startswith("reuse/") and item.name=="trace.json" and not historic:
                before,changes=expected_fifth(before)
                metadata[name]=dict(changes=changes,duplicates=["W1 c other","W2 a"],expected_rows=53)
            if name=="rules/phase4" and item.name=="results.json":
                src=Path(read(out/"rules-run.json")["source"])
                actual=sha(src/"combat-designer/addons/combat_designer/world.gd").lower()
                old="9e2922af05c90ed531edd19c1a3044a17119d632f58904904a9008167e1220e7" if historic else "1dad881930b33c66b1bd4a4146f4ff15821b749b10549d6f44413450e6467ed8"
                metadata["runtime_sha256"]=dict(before=before["runtime_sha256"],after=after["runtime_sha256"],source=actual)
                assert before.pop("runtime_sha256")==old and after.pop("runtime_sha256")==actual
            if before==after: diff=None
            else: diff=first_diff(before,after,0)
            diffs[str(item.relative_to(ref))]=diff
    ref_trials=ref/("rhythm/after/trials.jsonl" if historic else "rhythm/trials.jsonl")
    new_trials=out/"rhythm/trials.jsonl"
    if new_trials.exists() and (out/"rhythm-run.json").exists():
        x,y=read(ref_trials),read(new_trials)
        diffs["rhythm"]=first_diff(x,y,0) if x!=y else None
    checks={k:read(out/(k+"-run.json"))["passed"] if (out/(k+"-run.json")).exists() else False
            for k in ["compare","ground","rhythm","editor","legacy","windows","rules"]}
    checks["paired"]=all(v is None for v in diffs.values()) and "rhythm" in diffs and len(diffs)>90
    checks["nine"]=all(len(c["hits"])==9 and c["passed"] for c in read(out/"chains/verification.json")["cases"].values())
    record=dict(metadata=metadata,reference=str(ref),checks=checks,passed=all(checks.values()),first_differences=diffs,
                archive=read(out/"ground-run.json")["archive_sha256"],reference_rhythm=sha(ref_trials),
                rhythm=sha(new_trials) if new_trials.exists() else "")
    save(out/"raw-differences.json",raw)
    save(out/"audit.json",record)
    print(len(diffs),checks)
    for name,diff in diffs.items():
        if diff: print(name,str(diff)[:200])
    return record["passed"]

if __name__=="__main__":
    raise SystemExit(0 if audit(Path(sys.argv[1]),Path(sys.argv[2]),"--historic" in sys.argv) else 1)
