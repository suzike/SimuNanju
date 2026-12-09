function [blocks,lines]=downstreamBlocks(start,opts)
%DOWNSTREAMBLOCKS Recursively follow signal destinations from the given blocks.
% Crosses subsystem boundaries through Outport blocks and Goto/From pairs.
% Read-only: positions, ports and model state are not modified.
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
    if strcmp(get_param(h,'BlockType'),'Goto')
        tags=fromBlocks(model,get_param(h,'GotoTag'));
        for k=1:numel(tags), if ~isKey(seen,tags(k)), queue(end+1)=tags(k); end, end %#ok<AGROW>
    end
    ph=get_param(h,'PortHandles');
    for p=ph.Outport(:).'
        l=get_param(p,'Line');
        if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        pending=root;
        while ~isempty(pending)
            seg=pending(1); pending(1)=[];
            lines(end+1,1)=seg; %#ok<AGROW>
            kids=get_param(seg,'LineChildren'); pending=[pending(:);kids(kids>0)];
            d=get_param(seg,'DstPortHandle');
            for q=reshape(d,1,[])
                if q<=0, continue; end
                db=get_param(q,'Parent');
                if ~isKey(seen,get_param(db,'Handle')), queue(end+1)=get_param(db,'Handle'); end %#ok<AGROW>
                % Cross outward: an Outport inside a subsystem exposes an external sink.
                if strcmp(get_param(db,'BlockType'),'Outport')
                    sysPath=get_param(db,'Parent');
                    if ~strcmp(sysPath,bdroot(sysPath)) && strcmp(get_param(sysPath,'BlockType'),'SubSystem')
                        num=str2double(get_param(db,'Port'));
                        sph=get_param(sysPath,'PortHandles');
                        if num<=numel(sph.Outport)
                            ext=get_param(sph.Outport(num),'Line');
                            if ext>0
                                pending(end+1)=ext; %#ok<AGROW>
                            end
                        end
                    end
                end
            end
        end
    end
end
end

function hs=fromBlocks(model,tag)
hs=zeros(0,1);
fs=find_system(model,'FollowLinks','on','LookUnderMasks','all','BlockType','From');
for k=1:numel(fs)
    if strcmp(get_param(fs{k},'GotoTag'),tag), hs(end+1,1)=get_param(fs{k},'Handle'); end %#ok<AGROW>
end
end
