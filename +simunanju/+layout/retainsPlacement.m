function ok = retainsPlacement(before,after,fixedRows)
%RETAINSPLACEMENT Acceptance contract for Refine Layout. Annotated signal
% semantics are checked separately. Match rows by canonical block name.
ok=isequal(size(before),size(after)); if ~ok || isempty(before),return;end
if ~isequal(before(:,3:4)-before(:,1:2),after(:,3:4)-after(:,1:2)),ok=false;return;end
d=abs(after(:,1:2)-before(:,1:2)); moved=find(any(d~=0,2));
if nargin<3, fixedRows=[]; end
if any(d(:)>50) || any(d(fixedRows,:)~=0,'all'),ok=false;return;end
for i=reshape(moved,1,[])
    r=before(i,:); hit=r(1)<before(:,3) & before(:,1)<r(3) & r(2)<before(:,4) & before(:,2)<r(4);
    hit(i)=false;
    if ~any(hit),ok=false;return;end
end
end
