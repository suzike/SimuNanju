function obs=write_acceptance_observations(outDir,openWindows)
%WRITE_ACCEPTANCE_OBSERVATIONS Combine two acceptance runs without new claims.
% Reads measurements.json from run_complex_preview_test, re-checks that the
% accepted copies and the frozen source are semantically identical, measures
% label clearance with the documented proxy, and compares auto vs refine
% descriptively. No reference tool is run and no cross-product ratio is made.
arguments
    outDir (1,1) string
    openWindows (1,1) logical = true
end
files=dir(fullfile(outDir,'tp*','measurements.json'));
assert(numel(files)==2,'Expected exactly two acceptance evidence files.');
ev=cell(1,2);
for k=1:2
    ev{k}=jsondecode(fileread(fullfile(files(k).folder,files(k).name)));
end
if strcmp(ev{1}.mode,'refine'), ev=ev([2 1]); end
assert(strcmp(ev{1}.mode,'auto')&&strcmp(ev{2}.mode,'refine'),'Need one auto and one refine run.');
a=ev{1}; b=ev{2};
assert(strcmp(a.sourceChecksum,b.sourceChecksum),'The two runs used different inputs.');
suffix=a.scope(numel(get_param(load_system(a.source),'Name'))+1:end);
sModel=load_system(a.source); aModel=load_system(a.previewFile); rModel=load_system(b.previewFile);
sScope=[get_param(sModel,'Name') suffix]; aScope=[get_param(aModel,'Name') suffix];
rScope=[get_param(rModel,'Name') suffix];
hashes=@(p) Simulink.getFileChecksum(p); h0=[hashes(a.source),hashes(a.previewFile),hashes(b.previewFile)];
[semS,geoS]=simunanju.layout.diagramSignature(sScope);
[semA,geoA]=simunanju.layout.diagramSignature(aScope);
[semR,geoR]=simunanju.layout.diagramSignature(rScope);
assert(isequaln(semS,semA)&&isequaln(semS,semR),'Accepted copies differ semantically from the frozen source.');
labels=struct();
for k=1:3
    scopes={sScope,aScope,rScope}; names={'source','auto','refine'};
    lr=simunanju.layout.protectSignalLabels(scopes{k});
    labels.(names{k})=struct('labels',lr.labels,'possibleShortages',lr.possibleShortages, ...
        'measuredRenderedBoxes',lr.measuredRenderedBoxes,'changedModel',lr.changedModel);
end
cmp=simunanju.compareLayoutOutputs(sScope,aScope,rScope);
assert(cmp.semanticMatch&&~cmp.protocolMatched&&isempty(cmp.speedup));
h1=[hashes(a.source),hashes(a.previewFile),hashes(b.previewFile)];
assert(isequal(h0,h1),'Diagnostics modified an input file.');
obs=struct('generatedAt',char(datetime('now','Format','yyyy-MM-dd HH:mm:ss')), ...
    'matlab',version, ...
    'fixture',struct('path',a.source,'checksum',a.sourceChecksum,'modelBlockCount',a.modelBlockCount, ...
        'scopeBlockCount',a.scopeBlockCount,'semanticMatchAcrossCopies',true), ...
    'auto',runSummary(a),'refine',runSummary(b), ...
    'labelProxy',labels, ...
    'labelCaveat',['Horizontal-clearance estimate only: the widest unobstructed horizontal wire segment and the ', ...
        'unobstructed corridor on the root segment midpoint row are both measured; clearSpan is the larger. ', ...
        'Character widths are 0.6/1.0 em at 96 dpi plus 6 px. Still an estimate: no rendered glyph box, zoom or ', ...
        'multi-line stacking; an anchor row with no blocks is capped at 1e6 px.'], ...
    'comparison',struct('status',cmp.status,'protocolMatched',cmp.protocolMatched, ...
        'speedup',cmp.speedup,'timingNote',cmp.timingNote,'rows',cmp.rows, ...
        'note','auto vs refine only; both are SimuNanju outputs. Descriptive, not a product comparison.'), ...
    'boundaries',{{ ...
        '标签净空是估算代理，不是渲染后的标签包围盒；只计水平净空与锚点行走廊，不考虑字形、缩放与多行堆叠。', ...
        '只声明 Inport/Outport 端口；其他端口类型会被拒绝而不是猜测。', ...
        'Stateflow 与 Simulink Function 的 context 行为键尚未覆盖。', ...
        '仅比较同一输入的自动布局和精修结果，不作跨产品性能推断。', ...
        'Auto 的用时包含多轮收敛与仿真复核；不含出图、打开窗口的人工等待。'}}, ...
    'inputsUnchanged',true);
f=fopen(fullfile(outDir,'observations.json'),'wt','n','UTF-8'); assert(f>=0);
c=onCleanup(@() fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(obs,'PrettyPrint',true));
if openWindows
    open_system(sScope,'window'); set_param(sScope,'ZoomFactor','FitSystem');
    open_system(aScope,'window'); set_param(aScope,'ZoomFactor','FitSystem');
    drawnow;
end
fprintf('observations: %s\n',fullfile(outDir,'observations.json'));
fprintf('labels: source %d/%d, auto %d/%d, refine %d/%d (possible shortages)\n', ...
    labels.source.labels,labels.source.possibleShortages,labels.auto.labels,labels.auto.possibleShortages, ...
    labels.refine.labels,labels.refine.possibleShortages);
end

function s=runSummary(e)
s=struct('previewFile',e.previewFile,'review',e.review,'elapsedSeconds',e.elapsedSeconds, ...
    'strategy',e.strategy,'sweeps',e.stability.sweeps,'stable',e.stability.verified, ...
    'before',pick(e.before),'after',pick(e.after), ...
    'scalarSamplesCompared',e.scalarSamplesCompared,'maxAbsSignalError',e.maxAbsSignalError);
end

function m=pick(q)
keys={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends', ...
    'totalLineLength','layoutArea','uniqueLRBoundaries','score'};
m=struct();
for k=1:numel(keys), m.(keys{k})=q.(keys{k}); end
end
