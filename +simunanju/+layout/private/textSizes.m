function [width,height]=textSizes(handles,root,kind,text)
%TEXTSIZES Bound literal captions without opening a model editor or a figure.
% Use resolved model font defaults and nominal 96 DPI diagram coordinates.
width=zeros(size(handles)); height=width;
if isempty(handles) || all(cellfun(@isempty,text)), return; end
persistent ctx
if isempty(ctx), ctx = java.awt.font.FontRenderContext(java.awt.geom.AffineTransform(),true,true); end
keys={'FontName','FontSize','FontWeight','FontAngle'}; v=cell(size(keys));
for j=1:numel(keys)
    key=keys{j}; val=get_param(handles(:),key);
    if ~iscell(val), val={val}; end
    d=get_param(root,['Default' kind key]);
    for k=1:numel(handles)
        if isequal(val{k},-1) || isequal(val{k},'auto'), val{k}=d; end
    end
    v{j}=val;
end
for k=1:numel(handles)
    if isempty(text{k}), continue; end
    style=strcmp(v{3}{k},'bold')+2*strcmp(v{4}{k},'italic');
    font=java.awt.Font(v{1}{k},style,ceil(v{2}{k}*96/72));
    parts=regexp(text{k},'\r\n|\r|\n','split'); metrics=font.getLineMetrics('Ag',ctx);
    w=0;
    for i=1:numel(parts)
        bounds=font.getStringBounds(parts{i},ctx); w=max(w,double(bounds.getWidth()));
    end
    width(k)=ceil(w)+8; height(k)=ceil(numel(parts)*double(metrics.getHeight()))+4;
end
end
