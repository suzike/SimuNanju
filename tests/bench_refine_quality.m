function rows=bench_refine_quality(outDir,comparison)
%BENCH_REFINE_QUALITY Compare passes on the same saved Auto result.
% Separate from run_gate: never substitute a second action for the Auto score.
%   rows=bench_refine_quality(string(tempname));  % previous vs current Refine
%   rows=bench_refine_quality(string(tempname),"joint"); % Auto vs +joint-terminals
%   rows=bench_refine_quality(string(tempname),"order"); % both sequential orders
% Only the measured JSON and before/after canvas exports are retained.
arguments
    outDir (1,1) string = string(tempname)
    comparison (1,1) string {mustBeMember(comparison,["refine","joint","order"])} = "refine"
end
assert(batchStartupOptionUsed,'simunanju:test:BatchRequired','Run this comparison in an isolated -batch process.');
root=fileparts(fileparts(mfilename('fullpath')));
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
base=jsondecode(fileread(fullfile(root,'tests','layout_baseline.json')));
oldPath=path; restorePath=onCleanup(@()path(oldPath));
state=rng; restoreRng=onCleanup(@()rng(state));
addpath(root,'-begin'); addpath(demos,'-end');
[ok,msg,id]=mkdir(outDir);assert(ok && isempty(id),'Choose a new comparison directory. %s',msg);
fprintf('%s comparison: %s\n',comparison,outDir);
previous=["refine-height-fit","align-ports","refine-routing","refine-align","refine-overlaps","fan-trunks"];
rows=struct([]);
for k=1:numel(base.models)
    name=base.models(k).model; [~,label]=fileparts(name);
    [file,clean]=diagnosticCopy(fullfile(demos,name),true);
    work=fileparts(file);
    seed=makeSeed(file,work);
    review=fullfile(outDir,label);
    if comparison=="order"
        row=compareOrder(name,seed,work,review);
        fprintf('%s: crossings Auto %d, joint then refine %d, refine then joint %d\n', ...
            name,row.auto.numCrossings,row.jointThenRefine.numCrossings,row.refineThenJoint.numCrossings);
    else
        row=compare(name,seed,work,review,previous,comparison);
        fprintf('%s: X %d -> %d, bends %d -> %d, near %g -> %g, loops %g -> %g\n', ...
            name,row.previous.numCrossings,row.current.numCrossings,row.previous.numBends,row.current.numBends, ...
            row.previous.totalTooSmallLineLineDistance,row.current.totalTooSmallLineLineDistance, ...
            row.previous.numSelfCrossingFeedbackLoops,row.current.numSelfCrossingFeedbackLoops);
    end
    rows=[rows;row]; %#ok<AGROW>
    clear clean
end
report=fullfile(outDir,comparison+"_comparison.json");
f=fopen(report,'wt','n','UTF-8');assert(f>=0);
closeFile=onCleanup(@()fclose(f)); fprintf(f,'%s\n',jsonencode(rows,'PrettyPrint',true));clear closeFile
assert(~any([rows.regression]),'One or more models regressed; inspect %s.',report);
end

function seed=makeSeed(file,work)
h=load_system(file); owned=onCleanup(@()close_system(h,0));
seed=simunanju.previewLayout(h,'OutputDir',work,'OpenPreview',false,'ForceReevaluate',true);
assert(seed.accepted && seed.stability.verified,'No stable automatic output: %s',seed.reason);
end

function row=compare(name,seed,work,review,previous,comparison)
row.model=name; row.auto=summary(seed.metrics);
protected={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
    'numCrossings','numBends','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
if comparison=="joint"
    assert(~any(strcmp({seed.trials.strategy},'joint-terminals')),'The seed already included the experimental pass.');
    row.previous=row.auto; row.previousStrategy=seed.strategy;
    mode="auto"; modes="joint-terminals";
    protected=[protected,{'totalLineLength','layoutArea'}];
else
    [row.previous,row.previousStrategy]=runArm(seed,work,"refine",previous,[],review);
    mode="refine"; modes=strings(1,0);
end
[row.current,row.strategy,row.movedBlocks,row.exported]=runArm(seed,work,mode,modes,row.previous,review);
a=cellfun(@(f)row.previous.(f),protected); b=cellfun(@(f)row.current.(f),protected);
assert(all(isfinite([a b])),'%s: cannot compare unmeasured values.',name);
row.regression=any(b>a); row.improved=~row.regression && any(b<a);
end

function row=compareOrder(name,seed,work,review)
% A rejected step keeps its input file. Reload the actual accepted result
% for the next step instead of adding the two independent improvements.
row.model=name; row.auto=summary(seed.metrics);
empty=strings(1,0); joint="joint-terminals";
[row.joint,~,~,~,afterJoint]=runArm(seed,work,"auto",joint,row.auto,fullfile(review,'joint'));
[row.refine,~,~,~,afterRefine]=runArm(seed,work,"refine",empty,row.auto,fullfile(review,'refine'));
row.jointThenRefine=runArm(afterJoint,work,"refine",empty,row.joint,fullfile(review,'jointThenRefine'));
row.refineThenJoint=runArm(afterRefine,work,"auto",joint,row.refine,fullfile(review,'refineThenJoint'));
% The two orders are alternatives, not a promise that one dominates the
% other. Compare each with its own input. Refine may trade length or area.
fields=fieldnames(row.auto);
protected=setdiff(fields,{'totalLineLength','layoutArea'});
row.regression=worse(row.auto,row.joint,fields) || worse(row.refine,row.refineThenJoint,fields) || ...
    worse(row.auto,row.refine,protected) || worse(row.joint,row.jointThenRefine,protected);
end

function tf=worse(before,after,fields)
a=cellfun(@(f)before.(f),fields); b=cellfun(@(f)after.(f),fields);
assert(all(isfinite([a;b])),'Cannot compare unmeasured values.');
tf=any(b>a);
end

function [q,strategy,moved,exported,winner]=runArm(seed,work,mode,modes,prior,review)
% Start each arm with a new load; a no-op means keeping that exact seed.
h=load_system(seed.file); owned=onCleanup(@()close_system(h,0)); name=seed.previewScope;
[sem,g,tree]=simunanju.layout.diagramSignature(name); hash=Simulink.getFileChecksum(seed.file);
q=summary(simunanju.metrics.layoutMetrics(name)); assert(isequaln(q,summary(seed.metrics)));
r=simunanju.previewLayout(name,'OutputDir',work,'Mode',mode,'Strategies',modes, ...
    'OpenPreview',false,'ForceReevaluate',true);
assert(r.stability.verified && ~r.cancelled,'%s',r.reason);
strategy=r.strategy; moved=0; exported=false; winner=seed;
if r.accepted
    winner=r;
    v=load_system(r.file); owner=onCleanup(@()close_system(v,0));
    [s1,g1,t1]=simunanju.layout.diagramSignature(r.previewScope);
    assert(isequaln(sem,s1) && isequal(tree,t1));
    if ~isempty(prior) && ~isequaln(summary(r.metrics),prior)
        simunanju.writeLayoutReview(r,review); exported=true;
    end
    clear owner
    ctx=simunanju.Context(name); st=ctx.undoStack(); depth=st.depth();
    rep=simunanju.applyLayoutInPlace(r,ctx); moved=rep.movedBlocks;
    assert(rep.undo && st.depth()==depth+1); verify(name,sem,g1,tree);
    q=summary(simunanju.metrics.layoutMetrics(name));assert(isequaln(q,summary(r.metrics)));
    st.undo();verify(name,sem,g,tree);st.redo();verify(name,sem,g1,tree);
else
    assert(isempty(r.file));verify(name,sem,g,tree);
end
assert(strcmp(hash,Simulink.getFileChecksum(seed.file)));
end

function verify(name,sem,geo,tree)
[s,g,t]=simunanju.layout.diagramSignature(name);
assert(isequaln(s,sem) && isequaln(g,geo) && isequal(t,tree),'Live diagram did not reproduce the accepted frame.');
end

function m=summary(q)
fields={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings', ...
    'numBends','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops','totalLineLength','layoutArea'};
m=struct();for k=1:numel(fields), m.(fields{k})=q.(fields{k}); end
end
