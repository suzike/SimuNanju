function moved=clearNoteCollisions(scope)
%CLEARNOTECOLLISIONS Move obstructed, unambiguous text on a disposable winner.
% R2023b Position is [left top right bottom]. Never regenerate rich text,
% move a group or displace a small, block-specific callout to a distant row.
scope=getfullname(get_param(scope,'Handle')); moved=0;
query={'SearchDepth',1,'FindAll','on','FollowLinks','off','IncludeCommented','on','Parent',scope};
notes=find_system(scope,query{:},'Type','annotation'); notes=notes(:);
if isempty(notes) || numel(notes)>64 || ~all(strcmp(get_param(notes,'AnnotationType'),'note_annotation')),return;end
bs=find_system(scope,query{:},'Type','block'); bs=bs(:);
if numel(bs)<2 || numel(bs)>200,return;end
boxes=double(cell2mat(get_param(bs,'Position')));
[labels,shown]=captionBoxes(bs,boxes,bdroot(scope));
[~,detail]=simunanju.metrics.layoutMetrics(scope); p=detail.segments;
if size(p,1)>2000,return;end
lines=[min(p(:,1:2),p(:,3:4)) max(p(:,1:2),p(:,3:4))];
fixed=[boxes;labels(shown,:);lines];
rect=zeros(numel(notes),4); text=strings(numel(notes),1);
for k=1:numel(notes)
    a=get_param(notes(k),'Object'); v=double(a.Position(:).');
    if numel(v)~=4 || any(~isfinite(v)) || any(v(3:4)<=v(1:2)),return;end
    rect(k,:)=v; text(k)=string(a.Text);
end
% Process in canvas order, independent of line/annotation handle allocation.
[~,order]=sortrows(rect,[2 1]);
for k=order.'
    b=rect(k,:); wh=b(3:4)-b(1:2); h=notes(k);
    % A blank fixed-size note may be the coloured background behind a block.
    % Rich text can also contain markup but no visible characters.
    if wh(1)<120 || wh(2)>96 || nnz(text==text(k))~=1 || ...
            strcmp(get_param(h,'IsImage'),'on') || strlength(strtrim(string(get_param(h,'PlainText'))))==0 || ...
            strcmp(get_param(h,'FixedWidth'),'on') || strcmp(get_param(h,'FixedHeight'),'on') || ...
            ~isempty(get_param(h,'ClickFcn')) || ...
            ~isempty(get_param(h,'LoadFcn')) || ~isempty(get_param(h,'DeleteFcn')) || ...
            strcmp(get_param(h,'UseDisplayTextAsClickCallback'),'on')
        continue
    end
    other=rect; other(k,:)=[]; obstacles=[fixed;other];
    if ~any(hit(b,obstacles,0)),continue;end
    % Keep headings above the drawing. For other text prefer a nearby free
    % row or a small horizontal slide. Do not expand the page sideways.
    title=strcmp(get_param(h,'FontWeight'),'bold') && b(2)<=min(boxes(:,2))+wh(2);
    if title
        y=min(obstacles(:,2))-wh(2)-18;
        if y>=b(2) || b(2)-y>180,continue;end
        delta=[0 y-b(2)];
    else
        delta=nearestSlot(b,obstacles);
    end
    if isempty(delta),continue;end
    next=b+[delta delta];
    if any(abs(next)>32760) || any(hit(next,obstacles,8)),continue;end
    a=get_param(h,'Object'); a.Position=next;
    assert(isequal(double(a.Position(:).'),next) && string(a.Text)==text(k), ...
        'simunanju:preview:Annotation','标注平移未能保留文字或大小。');
    rect(k,:)=next; moved=moved+1;
end
end

function delta=nearestSlot(b,obs)
% Only events on the edges of obstacles can change interval feasibility.
delta=[]; pad=14;
across=obs(:,1)<b(3)+pad & obs(:,3)>b(1)-pad;
rows=unique([obs(across,2)-pad-b(4);obs(across,4)+pad-b(2)]);
along=obs(:,2)<b(4)+pad & obs(:,4)>b(2)-pad;
cols=unique([obs(along,1)-pad-b(3);obs(along,3)+pad-b(1)]);
rows=rows(abs(rows)<=min(360,b(3)-b(1)) & b(2)+rows>=min(0,b(2)));
cols=cols(abs(cols)<=180 & b(1)+cols>=min(0,b(1)) & b(3)+cols<=max([obs(:,3);b(3)]));
trials=[zeros(size(rows)) rows;cols zeros(size(cols))];
[~,ix]=sort(sum(abs(trials),2));
for j=reshape(ix(1:min(end,64)),1,[])
    d=trials(j,:);
    if ~any(hit(b+[d d],obs,8)),delta=d;return;end
end
end

function tf=hit(b,obs,pad)
tf=all(obs(:,1:2)<b(3:4)+pad & obs(:,3:4)>b(1:2)-pad,2);
end
