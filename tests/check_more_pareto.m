function report = check_more_pareto(source,outFile)
%CHECK_MORE_PARETO Compare MoRe and SimuNanju metrics without running engines.
arguments
    source (1,1) string
    outFile (1,1) string = ""
end
manifestFile=source; if isfolder(source), manifestFile=fullfile(source,'manifest.json'); end
assert(isfile(manifestFile),'simunanju:morePareto:Manifest','Missing %s',manifestFile);
d=jsondecode(fileread(manifestFile)); names={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends','totalLineLength','layoutArea','layoutWidth','layoutHeight','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
% Keep the schema fixed across R2023b JSON decoding variants.
hard={'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'};
cases=d.cases; rows=repmat(rowTemplate(names),numel(cases),1);
for k=1:numel(cases)
    c=cases(k); rows(k).model=char(valueOr(c,'model',sprintf('case-%d',k))); a=valueOr(c,'more',struct()); b=valueOr(c,'simunanju',struct());
    rows(k).moreStatus=char(valueOr(a,'status','missing')); rows(k).simunanjuStatus=char(valueOr(b,'status','missing'));
    for j=1:numel(names), n=names{j}; rows(k).more.(n)=metric(a,n); rows(k).simunanju.(n)=metric(b,n); rows(k).delta.(n)=rows(k).simunanju.(n)-rows(k).more.(n); end
    rows(k).hardNoWorse=hardGate(rows(k).more,rows(k).simunanju,hard); [rows(k).status,rows(k).deficits]=classify(rows(k).more,rows(k).simunanju,names);
end
st=string({rows.status}); report=struct('schemaVersion',1,'source',char(manifestFile),'status','UNVERIFIED','metricNames',{names},'hardMetrics',{hard},'cases',rows);
report.summary=struct('total',numel(rows),'complete',nnz(st~="incomplete"),'dominates',nnz(st=="dominates"),'equal',nnz(st=="equal"),'mixed',nnz(st=="mixed"),'dominated',nnz(st=="dominated"),'incomplete',nnz(st=="incomplete"));
report.pass=~isempty(rows) && all(st~="incomplete") && all(ismember(st,["equal" "dominates"])); if report.pass, report.status='PASS_PARETO_NONWORSE'; end
if outFile=="" && isfolder(source), outFile=fullfile(source,'pareto_report.json'); end; if outFile~="", writeJson(outFile,report); end
end
function row=rowTemplate(names)
z=struct(); for k=1:numel(names), z.(names{k})=NaN; end
row=struct('model','','moreStatus','','simunanjuStatus','','more',z,'simunanju',z,'delta',z,'hardNoWorse',false,'status','incomplete','deficits',struct([]));
end
function v=valueOr(s,n,d)
v=d; if isstruct(s)&&isfield(s,n), v=s.(n); end
end
function v=metric(p,n)
v=NaN; if ~isstruct(p), return; end; if isfield(p,'metrics'), p=p.metrics; end; if ~isstruct(p)||~isfield(p,n), return; end; x=p.(n); if isstruct(x)&&isfield(x,'value'), x=x.value; end; if isnumeric(x)&&isscalar(x)&&isfinite(x)&&x>=0, v=double(x); end
end
function ok=hardGate(a,b,names)
ok=true; for k=1:numel(names), n=names{k}; if ~isfinite(a.(n))||~isfinite(b.(n))||b.(n)>a.(n)+32*eps(max([1 a.(n) b.(n)])), ok=false; return; end; end
end
function [s,def]=classify(a,b,names)
def=struct('metric',{},'more',{},'simunanju',{},'delta',{}); miss=false; worse=false; better=false;
for k=1:numel(names), n=names{k}; x=a.(n); y=b.(n); if ~isfinite(x)||~isfinite(y), miss=true; continue; end; d=y-x; tol=32*eps(max([1 x y])); if d>tol, worse=true; def(end+1)=struct('metric',n,'more',x,'simunanju',y,'delta',d); elseif d< -tol, better=true; end; end
if miss, s="incomplete"; elseif ~worse&&better, s="dominates"; elseif ~worse, s="equal"; elseif better, s="mixed"; else, s="dominated"; end
end
function writeJson(f,v)
fid=fopen(f,'wt','n','UTF-8'); assert(fid>=0); c=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(v,'PrettyPrint',true));
end
