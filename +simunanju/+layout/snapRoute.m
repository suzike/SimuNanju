function Q = snapRoute(Q,sp,dp)
%SNAPROUTE Move endpoints onto real ports while preserving orthogonality.
% Pulling only the adjacent waypoint breaks the next collinear run on a
% shared trunk or long detour when the real port is one or two pixels away
% from the rounded layout coordinate.
if size(Q,1) < 2, Q = [sp;dp]; return; end
if size(Q,1) == 2
    if abs(sp(2)-dp(2)) <= 1e-9
        Q = [sp;dp];
    else
        cx = round((sp(1)+dp(1))/2);
        Q = [sp; cx sp(2); cx dp(2); dp];
    end
    return;
end
d = diff(Q,1,1);
h = abs(d(:,2)) <= 1e-6 & abs(d(:,1)) > 1e-6;
v = abs(d(:,1)) <= 1e-6 & abs(d(:,2)) > 1e-6;
if any(~(h | v)), Q = [sp;dp]; return; end
Q(1,:) = sp; Q(end,:) = dp;
% Extend the first orientation through any collinear waypoint (the shared
% branch junction often has two consecutive horizontal segments).
firstH = h(1);
j = 1;
while j < size(Q,1)-1
    if j > 1 && ((firstH && ~h(j)) || (~firstH && ~v(j)))
        break;
    end
    if firstH
        Q(j+1,2) = sp(2);
    else
        Q(j+1,1) = sp(1);
    end
    j = j + 1;
end
% Extend the last orientation backwards through its collinear waypoints.
lastH = h(end);
i = size(Q,1)-1;
while i >= 2
    if (lastH && ~h(i)) || (~lastH && ~v(i)), break; end
    if lastH
        Q(i,2) = dp(2);
    else
        Q(i,1) = dp(1);
    end
    i = i - 1;
end
end
