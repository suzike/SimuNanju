function repairInCopy(file,suffix,baseline,signature,isCancelled,maxMove)
%REPAIRINCOPY Bounded coordinate search on a disposable, closed SLX copy.
% A failed guess is discarded by closing without saving. Only improvements
% relative to the last accepted state are saved. Never undo/replay line handles.
if nargin<5, isCancelled=[]; end
if nargin<6, maxMove=inf; end
[~,model]=fileparts(file); scope=[model suffix];
h=load_system(file); clearSaveHooks(h); c=onCleanup(@() close_system(h,0));
g=simunanju.layout.buildGraph(scope); blocks=g.blocks(:); n=numel(blocks);
pos=cell2mat(cellfun(@(p) get_param(p,'Position'),blocks,'UniformOutput',false));
original=pos; pairs=zeros(0,2);
for i=1:n-1
    j=find(pos(i,1)<pos(i+1:end,3)&pos(i+1:end,1)<pos(i,3)&pos(i,2)<pos(i+1:end,4)&pos(i+1:end,2)<pos(i,4))+i;
    pairs=[pairs;[repmat(i,numel(j),1),j(:)]];
end
clear c
current=baseline; budget=64;
for k=1:min(size(pairs,1),8)
    if budget<=0,break;end
    idx=pairs(k,:); a=pos(idx(1),:); b=pos(idx(2),:);
    if a(1)>=b(3)||b(1)>=a(3)||a(2)>=b(4)||b(2)>=a(4),continue;end
    % Compare moving either side; also shift both by half the correction.
    py=[b(4)-a(2)+8,b(2)-a(4)-8]; px=[b(3)-a(1)+8,b(1)-a(3)-8];
    shifts=[0 py(1);0 py(2);px(1) 0;px(2) 0];
    [~,order]=sort(sum(abs(shifts),2)); shifts=shifts(order,:);
    bestKey=[]; bestMove=[]; bestMetrics=[];
    for s=1:size(shifts,1)
        for fraction=[1 0 .5]
            if ~isempty(isCancelled) && isCancelled(), return; end
            if budget<=0,break;end
            shift=shifts(s,:); left=round(fraction*shift); right=left-shift;
            if any(abs([a(1:2)+left;b(1:2)+right]-original(idx,1:2))>maxMove,'all'),continue;end
            budget=budget-1;
            run=load_system(file); clearSaveHooks(run); cleanup=onCleanup(@() close_system(run,0));
            if any(left),set_param(blocks{idx(1)},'Position',a+[left left]);end
            if any(right),set_param(blocks{idx(2)},'Position',b+[right right]);end
            candidate=simunanju.metrics.layoutMetrics(scope);
            ok=simunanju.metrics.qualityGate(current,candidate);
            if ok
                key=[candidate.numBlockOverlaps,candidate.numLinesCrossingBlocks,candidate.numNonOrthogonalSegments,candidate.numCrossings,candidate.numBends,candidate.totalLineLength];
                if isempty(bestKey),take=true;else,ix=find(key~=bestKey,1);take=~isempty(ix)&&key(ix)<bestKey(ix);end
                if take && isequaln(simunanju.layout.diagramSignature(scope),signature)
                    bestKey=key; bestMove=[left;right]; bestMetrics=candidate;
                end
            end
            clear cleanup
        end
    end
    if ~isempty(bestMove)
        run=load_system(file); clearSaveHooks(run); cleanup=onCleanup(@() close_system(run,0));
        for i=1:2
            d=bestMove(i,:); if any(d),pos(idx(i),:)=pos(idx(i),:)+[d d];set_param(blocks{idx(i)},'Position',pos(idx(i),:));end
        end
        save_system(run,file,'SaveDirtyReferencedModels','off'); clear cleanup
        current=bestMetrics;
    end
end
end

function clearSaveHooks(h)
try
    set_param(h,'PreSaveFcn','','PostSaveFcn','','CloseFcn','');
catch
end
end
