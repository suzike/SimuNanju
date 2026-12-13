function state = followAnnotations(scope, state, followComments)
%FOLLOWANNOTATIONS Keep annotations attached to the blocks they describe.
%   A layout moves blocks but not annotations, so an Area that used to frame a
%   group is left behind as a huge empty rectangle, and a Comment that sat above
%   a block stays where that block used to be. Capture the membership BEFORE
%   moving anything, then call again with that state AFTER the move.
%
%   state = followAnnotations(scope)              % capture, then layout
%   followAnnotations(scope, state)               % apply
%   state = followAnnotations(scope, [], false)   % areas only (partial layout)
%
%   Areas are moved only when they really contained at least two blocks. A
%   comment moves only when exactly one block sits directly below it and its
%   horizontal overlap is at least half the comment's width: a full-width title
%   above many blocks is ambiguous and stays put. Comments inside a moved Area
%   are carried by the Area, not twice.
arguments
    scope
    state = []
    followComments (1,1) logical = true
end

anns = find_system(scope,'FindAll','on','Type','annotation');
if isempty(state)
    state = struct('areas',struct('h',{},'pos',{},'members',{}), ...
        'comments',struct('h',{},'pos',{},'anchor',{},'base',{}));
    if isempty(anns), return; end
    bs = find_system(scope,'SearchDepth',1,'Type','block','Parent',scope);
    bs = bs(~strcmp(bs,scope));
    % Collect every area rectangle FIRST: a comment may be listed before the
    % area that contains it, and moving it twice would tear it out of the frame.
    areaRect = zeros(0,4);
    for k = 1:numel(anns)
        try
            obj = get_param(anns(k),'Object');
            p = double(obj.Position(:).');
            if numel(p) == 4 && all(isfinite(p)) && strcmpi(obj.Type,'area')
                areaRect(end+1,:) = p; %#ok<AGROW>
            end
        catch
        end
    end
    for k = 1:numel(anns)
        try
            obj = get_param(anns(k),'Object');
            p = double(obj.Position(:).');
            if numel(p) ~= 4 || ~all(isfinite(p)), continue; end
            if strcmpi(obj.Type,'area')
                inside = {};
                for j = 1:numel(bs)
                    q = double(get_param(bs{j},'Position'));
                    cx = (q(1)+q(3))/2; cy = (q(2)+q(4))/2;
                    if cx >= p(1) && cx <= p(1)+p(3) && cy >= p(2) && cy <= p(2)+p(4)
                        inside{end+1,1} = bs{j}; %#ok<AGROW>
                    end
                end
                if numel(inside) >= 2
                    state.areas(end+1) = struct('h',anns(k),'pos',p,'members',{inside}); %#ok<AGROW>
                end
            elseif followComments
                if any(p(1) >= areaRect(:,1) & p(1)+p(3) <= areaRect(:,1)+areaRect(:,3) & ...
                        p(2) >= areaRect(:,2) & p(2)+p(4) <= areaRect(:,2)+areaRect(:,4))
                    continue   % the enclosing Area carries it
                end
                [anchor,base,ok] = commentAnchor(p,bs);
                if ok
                    state.comments(end+1) = struct('h',anns(k),'pos',p, ...
                        'anchor',string(anchor),'base',base); %#ok<AGROW>
                end
            end
        catch
        end
    end
    return
end
for k = 1:numel(state.areas)
    a = state.areas(k);
    if a.h <= 0 || ~ishandle(a.h), continue; end
    lo = [inf inf]; hi = [-inf -inf]; n = 0;
    for j = 1:numel(a.members)
        b = a.members{j};
        if getSimulinkBlockHandle(b) <= 0, continue; end
        q = double(get_param(b,'Position'));
        lo = min(lo,q(1:2)); hi = max(hi,q(3:4)); n = n + 1;
    end
    if n < 2, continue; end
    pad = 24;
    r = [lo(1)-pad, lo(2)-pad, (hi(1)-lo(1))+2*pad, (hi(2)-lo(2))+2*pad];
    setPosition(a.h,r);
end
for k = 1:numel(state.comments)
    c = state.comments(k);
    if c.h <= 0 || ~ishandle(c.h), continue; end
    if getSimulinkBlockHandle(char(c.anchor)) <= 0, continue; end
    q = double(get_param(char(c.anchor),'Position'));
    d = q(1:2) - c.base;            % move the comment exactly with its block
    if any(d ~= 0)
        r = [c.pos(1:2)+d, c.pos(3:4)];
        r(1) = max(r(1),0); r(2) = max(r(2),0);   % never write a negative annotation origin
        setPosition(c.h,r);
    end
end
end

function [anchor,base,ok] = commentAnchor(p,bs)
% The block this comment belongs to. On save/reload Simulink recomputes an
% annotation box from its text, so a comment often overlaps the block it
% describes instead of sitting neatly above it. Work with horizontal overlap
% against the BLOCK's width and require the comment to start above the block's
% middle; a caption that overlaps several blocks about equally is a diagram
% title, not a block comment, and is left alone.
anchor = ''; base = zeros(1,2); ok = false;
if isempty(bs), return; end
n = numel(bs); over = zeros(n,1); w = zeros(n,1); above = false(n,1);
for j = 1:n
    q = double(get_param(bs{j},'Position'));
    over(j) = min(p(1)+p(3),q(3)) - max(p(1),q(1));
    w(j) = q(3)-q(1);
    above(j) = p(2) < q(2) + 0.5*(q(4)-q(2));
end
use = above & w > 0 & over >= 0.5*w;
idx = find(use);
if isempty(idx), return; end
[ov,ord] = sort(over(idx),'descend'); idx = idx(ord);
if numel(idx) > 1 && ov(2) >= 0.8*ov(1), return; end   % ambiguous caption
anchor = bs{idx(1)};
q = double(get_param(anchor,'Position')); base = q(1:2);
ok = true;
end

function setPosition(h,r)
try
    obj = get_param(h,'Object');
    obj.Position = r;
catch
end
end
