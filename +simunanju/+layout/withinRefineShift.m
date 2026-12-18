function ok=withinRefineShift(rect,i,delta,kind,limit)
% Always measure from the original frame, not from the previous nudge.
a=rect(i,:); hit=all(a(1:2)<rect(:,3:4) & rect(:,1:2)<a(3:4),2); hit(i)=false;
if ~any(hit)
    ok=delta(1)==0 && abs(delta(2))<=limit;
    return
end
% Refinement has a hard 50-pixel displacement budget, including tag repair.
% Auto layout may use a larger local clearance; refinement must not.
budget=[50 50];
ok=all(abs(delta)<=budget);
end
