function [blocks,lines]=upstreamBlocks(start,opts)
%UPSTREAMBLOCKS Recursively follow signal sources from the given blocks.
% Crosses subsystem boundaries through Inport blocks and Goto/From pairs.
% Read-only: positions, ports and model state are not modified.
% opts.MaxNodes caps the traversal (default 5000).
arguments
    start
    opts.MaxNodes (1,1) double = 5000
end
model=bdroot(getfullname(start(1)));
blocks={}; lines=[]; seen=containers.Map('KeyType','double','ValueType','logical');
queue=double(start(:));
while ~isempty(queue) && numel(blocks)<opts.MaxNodes
    h=queue(1); queue(1)=[];
    if isKey(seen,h), continue; end
    seen(h)=true; path=getfullname(h); blocks{end+1,1}=path; %#ok<AGROW>
    type=get_param(h,'BlockType');
    if strcmp(type,'From')
        tags=gotoTags(model,get_param(h,'GotoTag'));
        for k=1:numel(tags), if ~isKey(seen,tags(k)), queue(end+1)=tags(k); end, end %#ok<AGROW>
    end
    ph=get_param(h,'PortHandles');
    for p=ph.Inport(:).'
        l=get_param(p,'Line');
        if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        lines(end+1,1)=root; %#ok<AGROW>
        src=get_param(root,'SrcPortHandle');
        if ~isscalar(src)||src<=0, continue; end
        sb=get_param(src,'Parent');
        if ~isKey(seen,get_param(sb,'Handle')), queue(end+1)=get_param(sb,'Handle'); end %#ok<AGROW>
        % Cross a subsystem boundary: the Inport inside exposes an external source.
        if strcmp(get_param(sb,'BlockType'),'Inport')
            sysPath=get_param(sb,'Parent');
            if ~strcmp(sysPath,bdroot(sysPath)) && strcmp(get_param(sysPath,'BlockType'),'SubSystem')
                num=str2double(get_param(sb,'Port'));
                sph=get_param(sysPath,'PortHandles');
                if num<=numel(sph.Inport)
                    ext=get_param(sph.Inport(num),'Line');
                    if ext>0
                        er=ext; while get_param(er,'LineParent')~=-1, er=get_param(er,'LineParent'); end
                        lines(end+1,1)=er; %#ok<AGROW>
                        es=get_param(er,'SrcPortHandle');
                        if isscalar(es)&&es>0
                            eb=get_param(es,'Parent');
                            if ~isKey(seen,get_param(eb,'Handle')), queue(end+1)=get_param(eb,'Handle'); end %#ok<AGROW>
                        end
                    end
                end
            end
        end
    end
end
end

function hs=gotoTags(model,tag)
hs=zeros(0,1);
gs=find_system(model,'FollowLinks','on','LookUnderMasks','all','BlockType','Goto');
for k=1:numel(gs)
    if strcmp(get_param(gs{k},'GotoTag'),tag), hs(end+1,1)=get_param(gs{k},'Handle'); end %#ok<AGROW>
end
end
