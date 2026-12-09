function evidence = test_selection_contract(fixtureFile)
%TEST_SELECTION_CONTRACT Run both public selection portfolios on a SAVED fixture.
% Pass the source (not the already-optimized preview), e.g. the 148-block
% Tracking/ChannelBank produced by make_complex_fixture. No model is created
% or instrumented for the test. A preloaded source is left loaded. The two
% published copies are independently inspected, then the test's temp dir is
% removed. No single strategy is required to win either portfolio.
[ok,attr] = fileattrib(char(fixtureFile)); assert(ok && isscalar(attr) && ~attr.directory,'Expected an existing fixture file.');
file = attr.Name; [~,model,ext] = fileparts(file); assert(strcmpi(ext,'.slx'),'Expected a saved SLX.');
loaded = bdIsLoaded(model);
if loaded
    h = get_param(model,'Handle'); [ok,live] = fileattrib(get_param(h,'FileName'));
    assert(ok && strcmp(live.Name,file),'A different file with this model name is loaded.');
else
    h = load_system(file);
end
closeSource = onCleanup(@() closeOwned(h,~loaded));assert(strcmp(get_param(h,'Dirty'),'off'),'Refusing to test a dirty source.');
scope = [model '/Tracking/ChannelBank'];
% Two complete physical closed loops, including state fan-outs, mixed
% Next -> {State, outside Pack} trees, and shared Command/Trim input nets.
part = ["Drive";"Trim";"Error";"RateLaw";"State";"Next"];
names = [part+"_c01_s01";part+"_c02_s01"];
base = simunanju.metrics.layoutMetrics(scope); assert(base.numBlocks>=148,'Fixture layer is too small.');
[s0,g0] = simunanju.layout.diagramSignature(scope);
[guard,v0] = simunanju.layout.selectionGuard(scope,names);
assert(nnz(v0.selected)==12 && numel(guard.blockNames)==base.numBlocks-12 && ...
    ~isempty(guard.independentSegments) && any(v0.mixedSinks) && ~isempty(guard.fixedLimbs), ...
    'Fixture did not exercise independent, internal and mixed branch geometry.');
% The signature has its own (src, descendant sinks, points) enumeration; do
% not rely solely on comparing two snapshots from the code under test.
w0 = wiresOutside(g0,names); assert(~isempty(w0.independent));
source = blocksUnder(model); bytes = fileBytes(file);
folder = tempname; [ok,msg] = mkdir(folder); assert(ok,'%s',msg);
removeFolder = onCleanup(@() rmdir(folder,'s'));modes = ["auto","refine"];
portfolios = {["selection-auto","selection-route","selection-refine"], ...
              ["selection-refine","selection-align","selection-route"]};
evidence = struct('fixture',file,'scopeBlocks',base.numBlocks,'names',names, ...
    'independentSegments',numel(w0.independent),'fixedMixedLimbs',numel(guard.fixedLimbs), ...
    'boundarySegments',numel(w0.boundary),'annotations',numel(guard.annotations));
for j = 1:numel(modes)
    mode=modes(j); strategies=portfolios{j};
    r=simunanju.previewLayout(scope,'Selection',names,'Strategies',strategies,'Mode',mode, ...
        'OpenPreview',false,'OutputDir',folder);
    [s1,g1]=simunanju.layout.diagramSignature(scope);
    assert(strcmp(get_param(h,'Dirty'),'off') && isequal(fileBytes(file),bytes) && isequaln(s0,s1) && ...
        isequaln(g0,g1) && isequaln(source,blocksUnder(model)) && ...
        isequaln(guard,simunanju.layout.selectionGuard(scope,names)), 'The live source or saved SLX changed.');
    assert(isequal(reshape(string({r.trials.strategy}),1,[]),strategies),'Wrong selection portfolio.');
    why=strjoin({r.trials.reason},'; ');
    assert(r.accepted && ~r.cancelled && isfile(r.file) && strlength(string(r.strategy))>0 && ...
        any([r.trials.accepted] & strcmp({r.trials.strategy},r.strategy)), ...
        'No accepted %s selection preview: %s',char(mode),why);
    [~,copyName] = fileparts(r.file); assert(~strcmp(copyName,model) && ~bdIsLoaded(copyName));
    copy=load_system(r.file); closeCopy=onCleanup(@() closeOwned(copy,true));
    copyScope=[copyName scope(numel(model)+1:end)]; assert(strcmp(copyScope,r.previewScope));
    [s2,g2]=simunanju.layout.diagramSignature(copyScope); assert(isequaln(s0,s2),'Signal semantics changed.');
    assert(isequaln(guard,simunanju.layout.selectionGuard(copyScope,names)),'External selection guard changed.');
    w2=wiresOutside(g2,names); assert(isequaln(w0.independent,w2.independent),'Independent signal points changed.');
    snapshot=blocksUnder(copyName); assert(isequal(source.paths,snapshot.paths) && isequal(source.types,snapshot.types));
    selected=ismember(source.paths,string(scope(numel(model)+2:end))+"/"+names);
    old=source.rect; new=snapshot.rect; movable=selected & ~ismember(source.types,["Inport","Outport"]);
    assert(nnz(selected)==numel(names) && isequal(old(~selected,:),new(~selected,:)), ...
        'A block outside the selected layer/region moved (including a RateLaw descendant).');
    assert(isequal(old(:,3:4)-old(:,1:2),new(:,3:4)-new(:,1:2)),'A block was resized.');
    delta=new(:,1:2)-old(:,1:2); moved=any(delta~=0,2); maxXY=max(abs(delta),[],1);
    boundaryChanged=~isequal(w0.boundary,w2.boundary);
    if ~any(moved), assert(~boundaryChanged,'A stationary selection changed boundary or mixed line points.'); end
    if mode=="refine", assert(all(maxXY<=50) && ~any(moved & ~movable),'Refine exceeded its displacement envelope.'); end
    % Check the actual winner's contract, without assuming it was a given strategy.
    switch string(r.strategy)
        case "selection-route"
            assert(~any(moved),'Routing moved a block.');
        case "selection-refine"
            allowed=false(size(selected)); inLayer=ismember(source.paths,string(scope(numel(model)+2:end))+"/"+v0.names);
            allowed(inLayer)=originalOverlaps(old(inLayer,:));
            assert(all(maxXY<=50) && ~any(moved & ~(movable & allowed)),'Moved an initially fixed block.');
        case "selection-align"
            assert(maxXY(1)==0,'Y alignment changed a column.');
            checkOrder(old(selected,:),new(selected,:));
    end
    after=simunanju.metrics.layoutMetrics(copyScope); [accepted,reason]=simunanju.metrics.qualityGate(base,after);
    assert(accepted,'Reopened copy failed the normal quality gate: %s',reason);
    assert(isequaln(measure(base),measure(r.baseline)) && isequaln(measure(after),measure(r.metrics)), ...
        'Reported measurements do not match the source and published geometry.');
    assert(after.numCrossings<base.numCrossings || after.numBends<base.numBends || ...
        after.totalLineLength<base.totalLineLength-.5,'No wire improvement for the closed-loop selection.');
    data=struct('winner',r.strategy,'before',measure(base),'after',measure(after), ...
        'moved',source.paths(moved),'maxDeltaXY',maxXY,'boundaryGeometryChanged',boundaryChanged, ...
        'externalUnchanged',true,'sourceUnchanged',true,'trials',r.trials);
    evidence.(char(mode))=data;
    fprintf(['PASS selection %s (%s), %d/%d blocks: crossing %d -> %d, bends %d -> %d, ' ...
        'length %.1f -> %.1f, overlaps %d -> %d; %d moved, max |dx dy| %s; ' ...
        '%d independent segments exact, boundary geometry changed=%d.\n'], ...
        char(mode),r.strategy,numel(names),base.numBlocks,base.numCrossings,after.numCrossings, ...
        base.numBends,after.numBends,base.totalLineLength,after.totalLineLength,base.numBlockOverlaps, ...
        after.numBlockOverlaps,nnz(moved),mat2str(maxXY),numel(w0.independent),boundaryChanged);
    clear closeCopy
end
end

function w=wiresOutside(g,names)
% diagramSignature.segments is a sorted multiset of JSON triples. Decode the
% endpoint KEYS, not visible signal labels or the current model's full path.
seg=g.segments(:); sourceKey=strings(size(seg)); noSelected=false(size(seg)); allSelected=noSelected;
for k=1:numel(seg)
    triple=jsondecode(char(seg(k))); src=jsondecode(triple{1}); s=ismember(string(src{1}),names);
    dst=string(triple{2}); d=false(numel(dst),1);
    for j=1:numel(dst), key=jsondecode(char(dst(j))); d(j)=ismember(string(key{1}),names); end
    % A segment may list a subset of a branched root's targets. Classify ALL
    % its segments by root identity, not just this leaf's destination.
    sourceKey(k)=string(triple{1}); noSelected(k)=~s && ~any(d); allSelected(k)=s && all(d);
end
if isempty(seg), w=struct('independent',seg,'boundary',seg); return; end
[~,~,net]=unique(sourceKey); fixed=accumarray(net,noSelected,[],@all); inside=accumarray(net,allSelected,[],@all);
w.independent=sort(seg(logical(fixed(net)))); w.boundary=sort(seg(~logical(fixed(net)|inside(net))));
end

function s=blocksUnder(model)
b=sort(find_system(model,'FollowLinks','off','LookUnderMasks','none','IncludeCommented','on','Type','block'));
b=b(:); s.paths=string(cellfun(@(v)v(numel(model)+2:end),b,'UniformOutput',false));
s.types=string(cellfun(@(v)get_param(v,'BlockType'),b,'UniformOutput',false));
r=cellfun(@(v)double(get_param(v,'Position')),b,'UniformOutput',false); s.rect=vertcat(r{:});
end

function a=originalOverlaps(p)
a=false(size(p,1),1);
for k=1:numel(a)
    hit=all(min(p(:,3:4),p(k,3:4))>max(p(:,1:2),p(k,1:2)),2); hit(k)=false; a(k)=any(hit);
end
end

function checkOrder(old,new)
for i=1:size(old,1)
    % Disjoint rows in the same horizontal band may not swap places.
    below=old(:,1)<old(i,3) & old(:,3)>old(i,1) & old(:,2)>=old(i,4);
    assert(all(new(below,2)>=new(i,4)),'Y alignment crossed an existing row.');
end
end

function x=measure(m)
x=struct('overlaps',m.numBlockOverlaps,'throughBlocks',m.numLinesCrossingBlocks, ...
    'diagonals',m.numNonOrthogonalSegments,'crossings',m.numCrossings,'bends',m.numBends,'length',m.totalLineLength);
end

function bytes=fileBytes(file)
f=fopen(file,'rb'); assert(f>=0,'Cannot open source fixture.'); cleanup=onCleanup(@() fclose(f));bytes=fread(f,inf,'*uint8');
end

function closeOwned(h,owned)
if owned && ishandle(h), close_system(h,0); end
end
