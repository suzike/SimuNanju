function [labels,shown]=captionBoxes(bs,rect,root)
% Approximate visible captions in diagram coordinates, including line breaks.
shown=strcmp(get_param(bs,'ShowName'),'on'); loc=get_param(bs,'NameLocation');
names=get_param(bs,'Name');
% R2023b returns a char row for one block and a cell array for multiple
% blocks. Normalize both forms before masking hidden captions.
if ~iscell(names), names={names}; end
names(~shown(:))={''};
[w,h]=textSizes(bs,root,'Block',names);
x=mean(rect(:,[1 3]),2); y=rect(:,4); top=strcmp(loc,'top'); y(top)=rect(top,2)-h(top);
labels=[floor(x-w/2) y ceil(x+w/2) y+h];
end
