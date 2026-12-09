function count = fitCollector(scope)
%FITCOLLECTOR Fit tall Mux/BusCreator input pins to naturally spaced source rows.
% Geometry only, without changing port order or reconstructing branch trees.
% Refuse inconsistent row order, unsupported orientations, and new collisions.
bs=find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
count=0; if isempty(bs),return;end
pos=cell2mat(cellfun(@(b)get_param(b,'Position'),bs(:),'UniformOutput',false));
for k=1:numel(bs)
    b=bs{k}; type=get_param(b,'BlockType');
    if ~ismember(type,{'Mux','BusCreator'}) || ~strcmp(get_param(b,'Orientation'),'right'),continue;end
    ph=get_param(b,'PortHandles'); n=numel(ph.Inport);
    if n<4,continue;end
    target=nan(n,1);
    for j=1:n
        l=get_param(ph.Inport(j),'Line'); if l==-1,continue;end
        p=get_param(l,'SrcPortHandle'); if ~isscalar(p)||p<=0,continue;end
        point=get_param(p,'Position'); if point(1)<pos(k,1),target(j)=point(2);end
    end
    idx=find(isfinite(target)); if numel(idx)<max(4,ceil(0.75*n)),continue;end
    pitch=diff(target(idx))./diff(idx); if any(pitch<=0),continue;end
    pitch=5*round(median(pitch)/5); if pitch<10,continue;end
    % R2023b centers a bank of equally spaced pins inside the collector icon.
    height=n*pitch; center=median(target(idx)-pitch*(idx-(n+1)/2));
    p=pos(k,:); top=round(center-height/2); candidate=[p(1),top,p(3),top+height];
    if height>32000 || isequal(candidate,p) || any(abs(candidate)>32760),continue;end
    neighbors=pos([1:k-1,k+1:end],:);
    if any(neighbors(:,1)<p(3)+5 & neighbors(:,3)>p(1)-5 & ...
           neighbors(:,2)<candidate(4)+5 & neighbors(:,4)>candidate(2)-5),continue;end
    set_param(b,'Position',candidate); pos(k,:)=candidate; count=count+1;
end
end
