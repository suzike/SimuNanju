function report = check_more_pareto(source,outFile)
%CHECK_MORE_PARETO Validate a native six-model comparison package.
% This checker only reads JSON. It never starts MATLAB models or calls either
% layout engine. Every expected model must occur exactly once, every metric
% must be finite, and every native result must be no worse than the frozen
% reference with at least one strict improvement.
arguments
    source (1,1) string
    outFile (1,1) string = ""
end
manifestFile=source;
if isfolder(source), manifestFile=fullfile(source,'manifest.json'); end
assert(isfile(manifestFile),'simunanju:morePareto:Manifest','Missing %s',manifestFile);
d=jsondecode(fileread(manifestFile));
names=metricNames(); expected=defaultModels();
if isfield(d,'cases'), cases=d.cases; else, cases=struct([]); end
if isempty(cases)
    rows=struct([]); ids=string.empty(0,1);
else
    rows=repmat(rowTemplate(names),numel(cases),1); ids=strings(numel(cases),1);
    for k=1:numel(cases)
        c=cases(k); rows(k).model=char(valueOr(c,'model',sprintf('case-%d',k))); ids(k)=string(rows(k).model);
        reference=sideValue(c,'reference','more'); native=sideValue(c,'native','simunanju');
        rows(k).referenceStatus=char(valueOr(reference,'status',valueOr(reference,'product','missing')));
        rows(k).nativeStatus=char(valueOr(native,'status',valueOr(native,'product','missing')));
        for j=1:numel(names)
            n=names{j}; rows(k).reference.(n)=metricValue(reference,n);
            rows(k).native.(n)=metricValue(native,n);
            rows(k).delta.(n)=rows(k).native.(n)-rows(k).reference.(n);
        end
        [rows(k).status,rows(k).deficits,rows(k).strictImprovement]=classify(rows(k).reference,rows(k).native,names);
        rows(k).hardNoWorse=hardNoWorse(rows(k).reference,rows(k).native);
    end
end
exactIds=isequal(sort(ids(:)),sort(expected(:))) && numel(ids)==numel(unique(ids)) && all(strlength(ids)>0);
statuses=string({rows.status});
report=struct('schemaVersion',2,'source',char(manifestFile),'status','INCOMPLETE', ...
    'pass',false,'metricNames',{names},'expectedModels',{cellstr(expected)}, ...
    'exactModelSet',exactIds,'cases',rows);
report.summary=struct('total',numel(rows),'complete',nnz(statuses~="incomplete"), ...
    'dominates',nnz(statuses=="dominates"),'equal',nnz(statuses=="equal"), ...
    'mixed',nnz(statuses=="mixed"),'dominated',nnz(statuses=="dominated"), ...
    'incomplete',nnz(statuses=="incomplete"));
report.validation=struct('noEmptySet',~isempty(rows),'noDuplicateIds',numel(ids)==numel(unique(ids)), ...
    'exactSixModels',exactIds,'allMetricsMeasured',all(statuses~="incomplete"));
report.pass=exactIds && ~isempty(rows) && all(statuses=="dominates");
if report.pass, report.status='PASS_NATIVE_PARETO';
elseif exactIds, report.status='FAIL_NATIVE_PARETO';
else, report.status='INCOMPLETE'; end
if outFile=="" && isfolder(source), outFile=fullfile(source,'pareto_report.json'); end
if outFile~="", writeJson(outFile,report); end
end

function names=metricNames()
names={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends', ...
    'totalLineLength','layoutArea','layoutWidth','layoutHeight','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
end
function names=defaultModels()
names=["slrgex_fuelsys" "slrgex_f14" "slrgex_sf_car" "slrgex_sf_climate_control" "slrgex_vdp" "slrgex_radar_eml"];
end
function row=rowTemplate(names)
z=struct(); for k=1:numel(names),z.(names{k})=NaN;end
row=struct('model','','referenceStatus','','nativeStatus','','reference',z,'native',z,'delta',z, ...
    'hardNoWorse',false,'strictImprovement',false,'status','incomplete','deficits',struct([]));
end
function v=valueOr(s,n,d)
v=d;if isstruct(s)&&isfield(s,n),v=s.(n);end
end
function s=sideValue(c,newName,oldName)
s=struct();if isstruct(c)&&isfield(c,newName),s=c.(newName);elseif isstruct(c)&&isfield(c,oldName),s=c.(oldName);end
end
function v=metricValue(p,n)
v=NaN;if ~isstruct(p),return;end
found=false;x=[];
if isfield(p,'reloadedMetrics')&&isstruct(p.reloadedMetrics)&&isfield(p.reloadedMetrics,n)
    candidate=p.reloadedMetrics.(n);
    if isstruct(candidate)&&isfield(candidate,'measured')&&logical(candidate.measured),x=candidate;found=true;
    elseif isnumeric(candidate)&&isscalar(candidate)&&isfinite(candidate),x=candidate;found=true;end
end
if ~found&&isfield(p,'metrics')&&isstruct(p.metrics)&&isfield(p.metrics,n),x=p.metrics.(n);found=true;end
if ~found,return;end
if isstruct(x)&&isfield(x,'value'),x=x.value;end
if isnumeric(x)&&isscalar(x)&&isreal(x)&&isfinite(x)&&x>=0,v=double(x);end
end
function ok=hardNoWorse(a,b)
hard={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};ok=true;
for k=1:numel(hard),n=hard{k};if ~isfinite(a.(n))||~isfinite(b.(n))||b.(n)>a.(n)+tolerance(a.(n),b.(n)),ok=false;return;end,end
end
function [s,def,strict]=classify(a,b,names)
def=struct('metric',{},'reference',{},'native',{},'delta',{});missing=false;worse=false;strict=false;
for k=1:numel(names)
    n=names{k};x=a.(n);y=b.(n);
    if ~isfinite(x)||~isfinite(y),missing=true;continue;end
    d=y-x;tol=tolerance(x,y);
    if d>tol,worse=true;def(end+1)=struct('metric',n,'reference',x,'native',y,'delta',d); %#ok<AGROW>
    elseif d< -tol,strict=true;end
end
if missing,s='incomplete';elseif ~worse&&strict,s='dominates';elseif ~worse,s='equal';elseif strict,s='mixed';else,s='dominated';end
end
function t=tolerance(a,b),t=32*eps(max([1 abs(a) abs(b)]));end
function writeJson(file,value)
fid=fopen(file,'wt','n','UTF-8');assert(fid>=0,'Cannot create %s.',file);cleanup=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(value,'PrettyPrint',true));
end
