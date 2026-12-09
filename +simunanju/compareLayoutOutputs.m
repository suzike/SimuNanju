function r=compareLayoutOutputs(source,candidate,reference,opts)
%COMPARELAYOUTOUTPUTS Measure three ALREADY LOADED scopes. No reference tool is run.
% Without a matching provenance protocol results are descriptive, not a product
% comparison. Caller-supplied timing records are never inferred from layout data.
% Protocol fields per result: inputChecksum, scopeSuffix, mode, selection, settings.
% Optional timing records: aSeconds, bSeconds, environmentA, environmentB,
% regimeA, regimeB. Only matched runs of the SAME mode qualify for speed ratios.
arguments
    source
    candidate
    reference
    opts.CandidateProtocol (1,1) struct = struct()
    opts.ReferenceProtocol (1,1) struct = struct()
    opts.Timing (1,1) struct = struct()
end
scopes={source,candidate,reference}; sem=cell(1,3); q=cell(1,3); suffix=cell(1,3); files=cell(1,3);
for i=1:3
    scopes{i}=getfullname(get_param(scopes{i},'Handle')); root=bdroot(scopes{i});files{i}=get_param(root,'FileName');
    suffix{i}=scopes{i}(numel(root)+1:end);
    sem{i}=simunanju.layout.diagramSignature(scopes{i});q{i}=simunanju.metrics.layoutMetrics(scopes{i});
end
match=isequaln(sem{1},sem{2})&&isequaln(sem{1},sem{3});
clean=all(cellfun(@(s)strcmp(get_param(bdroot(s),'Dirty'),'off'),scopes));
hash=''; if isfile(files{1}),hash=Simulink.getFileChecksum(files{1});end
protocol=clean && ~isempty(hash) && all(strcmp(suffix,suffix{1})) && ...
    sameProtocol(opts.CandidateProtocol,opts.ReferenceProtocol,hash,suffix{1});
fields={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends','totalLineLength','layoutArea'};
rows=struct('metric',{},'input',{},'candidate',{},'reference',{},'candidateMinusReference',{},'verdict',{});
for i=1:numel(fields)
    f=fields{i}; x=q{2}.(f); y=q{3}.(f); diff=x-y; verdict='descriptive';
    if ~match, verdict='not-comparable'; elseif protocol
        if abs(diff)<=32*eps(max([1 abs(x) abs(y)])),verdict='tie';elseif diff<0,verdict='candidate-lower';else,verdict='reference-lower';end
    end
    rows(end+1)=struct('metric',f,'input',q{1}.(f),'candidate',x,'reference',y,'candidateMinusReference',diff,'verdict',verdict); %#ok<AGROW>
end
r=struct('semanticMatch',match,'protocolMatched',protocol,'sourceChecksum',hash,'rows',rows,'speedup',[], ...
    'timingNote','Not measured or not comparable; no speed claim.','status','descriptive');
if ~match,r.status='not-comparable: semantic signature mismatch';return;end
if ~protocol,return;end
r.status='comparable under supplied matching provenance';
if ~speedComparable(opts.Timing),return;end
r.speedup=median(opts.Timing.bSeconds(:))/median(opts.Timing.aSeconds(:));
r.timingNote='Median reference seconds / candidate seconds; supplied records, not timed here.';
end
function yes=speedComparable(t)
need={'aSeconds','bSeconds','environmentA','environmentB','regimeA','regimeB'};
yes=all(isfield(t,need));
if ~yes,return;end
yes=positiveSamples(t.aSeconds)&&positiveSamples(t.bSeconds)&&isequal(numel(t.aSeconds),numel(t.bSeconds)) && ...
    isequaln(t.environmentA,t.environmentB)&&~isempty(t.environmentA) && ...
    isequaln(t.regimeA,t.regimeB)&&~isempty(t.regimeA);
end
function yes=sameProtocol(a,b,hash,suffix)
req={'inputChecksum','scopeSuffix','mode','selection','settings'};yes=false;
if ~all(isfield(a,req))||~all(isfield(b,req)),return;end
for k=1:numel(req), if ~isequaln(a.(req{k}),b.(req{k})),return;end,end
yes=strcmpi(a.inputChecksum,hash)&&strcmp(a.scopeSuffix,suffix)&&ismember(string(a.mode),["auto","refine"]) ...
    && isstruct(a.settings)&&isscalar(a.settings)&&~isempty(fieldnames(a.settings));
end
function yes=positiveSamples(x)
yes=isnumeric(x)&&isreal(x)&&isvector(x)&&numel(x)>=3&&all(isfinite(x(:))&x(:)>0);
end
