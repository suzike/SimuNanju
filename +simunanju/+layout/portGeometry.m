function [points,sides] = portGeometry(handles,pos)
%PORTGEOMETRY Real port offsets and facing side for a block.
%   points is P-by-2 [dx dy] relative to the block's top-left corner.
%   sides: 1=left, 2=right, 3=top, 4=bottom, 0=unknown.
points = nan(numel(handles),2);
sides = zeros(numel(handles),1);
pos = double(pos);
if numel(pos) < 4, return; end
for k = 1:numel(handles)
    if handles(k) <= 0, continue; end
    try
        pt = double(get_param(handles(k),'Position'));
    catch
        continue;
    end
    if numel(pt) < 2 || any(~isfinite(pt(1:2))), continue; end
    points(k,:) = pt(1:2) - pos(1:2);
    dx = points(k,1); dy = points(k,2);
    w = pos(3)-pos(1); h = pos(4)-pos(2);
    % Simulink port stubs commonly sit 15 px outside the block rectangle.
    % Classify by which side the stub projects from before falling back to
    % the nearest edge for ports drawn directly on the rectangle.
    inY = dy >= -0.5 && dy <= h + 0.5;
    inX = dx >= -0.5 && dx <= w + 0.5;
    if dx < 0 && inY
        sides(k) = 1;
    elseif dx > w && inY
        sides(k) = 2;
    elseif dy < 0 && inX
        sides(k) = 3;
    elseif dy > h && inX
        sides(k) = 4;
    else
        dist = [abs(dx), abs(w-dx), abs(dy), abs(h-dy)];
        [~,sides(k)] = min(dist);
    end
end
end
