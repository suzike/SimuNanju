function page = writeLayoutReview(r,folder)
%WRITELAYOUTREVIEW Export comparable Simulink renders and measured metrics.
% The source model and accepted preview must both be loaded. No web service.
% Writes into a fresh directory to avoid overwriting a previous measurement.
arguments
    r (1,1) struct
    folder (1,1) string
end
if ~r.accepted, error('simunanju:review:NoPreview','没有通过门槛的副本，不生成改善对照图。'); end
if isfolder(folder) && ~isempty(dir(fullfile(folder,'*.*')))
    entries=dir(folder); entries=entries(~ismember({entries.name},{'.','..'}));
    assert(isempty(entries),'simunanju:review:Exists','请选择空输出目录。');
end
if ~isfolder(folder), [ok,msg]=mkdir(folder); assert(ok,'%s',msg); end
[ok,a]=fileattrib(char(folder)); assert(ok); folder=a.Name;
print(['-s' r.scope],'-dpng','-r110',fullfile(folder,'before.png'));
print(['-s' r.previewScope],'-dpng','-r110',fullfile(folder,'after.png'));
hasDetail=exportDetail(folder);
page=fullfile(folder,'index.html'); f=fopen(page,'wt','n','UTF-8'); assert(f>=0,'Cannot create review page.');
closer=onCleanup(@() fclose(f));
fprintf(f,'<!doctype html><html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>SimuNanju · 布局对照</title>');
fprintf(f,['<style>body{margin:0 auto;padding:32px;max-width:1600px;font:16px system-ui,sans-serif;color:#183047;background:#f8fafc}h1{margin-bottom:4px}p{line-height:1.55}section{display:grid;grid-template-columns:1fr 1fr;gap:16px}figure{margin:0;background:white;border:1px solid #c9d6de;padding:12px;min-width:0}figcaption{font-weight:600;margin-bottom:10px}img{width:100%%;height:auto}table{border-collapse:collapse;background:white;margin:12px 0}th,td{padding:7px 18px;text-align:right;border:1px solid #c9d6de}th:first-child,td:first-child{text-align:left}.meta{color:#52677a}code{overflow-wrap:anywhere}@media(max-width:850px){section{grid-template-columns:1fr}body{padding:14px}}</style>']);
fprintf(f,'<h1>SimuNanju · 布局对照</h1><p class="meta">MATLAB R%s · %s · 输出策略 <b>%s</b></p>',esc(r.release),esc(r.scope),esc(r.strategy));
if isfield(r,'validation')
    v=r.validation;
    fprintf(f,'<p><strong>R%s 仿真复核：</strong>模型 %d 块，当前层 %d 块；%d 通道、%d 个采样时刻，连同两路记录探针共 %d 个标量值，最大绝对差为 %.4g。布局预览全程 %.2f 秒（不含仿真、打开窗口与出图）。</p>',esc(r.release),v.modelBlockCount,r.baseline.numBlocks,v.channels,v.ticks,v.samples,v.maxError,v.elapsed);
end
imp=r.baseline.numCrossings-r.metrics.numCrossings;
fprintf(f,'<p><b>交叉 %d → %d</b>（减少 %d）　·　折弯 %d → %d　·　块重叠 %d → %d</p>',r.baseline.numCrossings,r.metrics.numCrossings,imp,r.baseline.numBends,r.metrics.numBends,r.baseline.numBlockOverlaps,r.metrics.numBlockOverlaps);
fprintf(f,'<p>两图由 Simulink 实际渲染。点击任一图查看原始像素；表内几何距离使用模型坐标，不按缩放后的图片测量。</p>');
if hasDetail
    fprintf(f,'<h2>走线细节</h2><p>左为原图，右为副本。各截取全图上部相同高度的区域；点击下方全图可以检查其余通道。</p>');
    fprintf(f,'<a href="detail.png"><img src="detail.png" alt="原图与副本的走线细节，左前右后"></a><details><summary>展开完整图纸（点击图片查看原始像素）</summary>');
end
fprintf(f,'<section><figure><figcaption>原模型</figcaption><a href="before.png"><img src="before.png" alt="布局之前"></a></figure>');
fprintf(f,'<figure><figcaption>通过检查的独立副本</figcaption><a href="after.png"><img src="after.png" alt="布局之后"></a></figure></section>');
if hasDetail,fprintf(f,'</details>');end
if isfield(r,'kind') && strcmp(r.kind,'diagram-only')
    fprintf(f,'<p><b>仅图形预览。</b>这里的原图是内存画布的独立图形快照，不包含原工程的仿真配置和工作区；副本不用于替换原工程。</p>');
end
fprintf(f,'<h2>同一层的几何指标</h2><table><tr><th>指标</th><th>原图</th><th>副本</th></tr>');
fields={'numBlocks','numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends','totalLineLength','layoutArea','score'};
labels={'当前层块数','块重叠对','穿块线段','非正交线段','交叉','折弯','线总长（px）','包围盒面积（px²）','本工具评分（低为佳）'};
for k=1:numel(fields)
    fprintf(f,'<tr><td>%s</td><td>%s</td><td>%s</td></tr>',labels{k}, ...
        metricText(r.baseline,fields{k}),metricText(r.metrics,fields{k}));
end
% Supplemental readability metrics use the definitions in layoutMetrics.
more={'numAntiClockwiseEdges','numBulges','numTopPortClaws', ...
    'numEastWestPortsOffGrid','numSplitPointsBeyond80', ...
    'totalTooSmallLineLineDistance','numStackingStacks', ...
    'numSelfCrossingFeedbackLoops','numVerticalGapsAbove40'};
moreLabels={'反时针三段线','四段 bulge','顶端口 claw','East/West 端口离 5 网格', ...
    'split 超过 80 px','线距过近总长','阶梯线堆叠','反馈环自交','>40 px 纵向空带'};
for k=1:numel(more)
    fprintf(f,'<tr><td>%s</td><td>%s</td><td>%s</td></tr>',esc(moreLabels{k}), ...
        metricText(r.baseline,more{k}),metricText(r.metrics,more{k}));
end
if isfield(r,'stages')
    fprintf(f,'</table><h2>综合布局过程</h2><p>每一步使用上一次保留的布局。未采用的阶段沿用输入，只有最终结果可写回。</p>');
    fprintf(f,'<table><tr><th>阶段</th><th>判定</th><th>交叉</th><th>折弯</th><th>过近线长（px）</th><th>用时（秒）</th></tr>');
    titles={'自动布局','端点联合优化','精修布局'};
    for k=1:numel(r.stages)
        t=r.stages(k);
        if strcmp(t.status,'accepted'), result=['采用 ' t.strategy];
        elseif strcmp(t.status,'skipped'), result=['跳过：' t.reason];
        else, result=['保留上一步：' t.reason]; end
        fprintf(f,'<tr><td>%s</td><td>%s</td><td>%d</td><td>%d</td><td>%s</td><td>%.3f</td></tr>', ...
            titles{k},esc(result),t.metrics.numCrossings,t.metrics.numBends, ...
            metricText(t.metrics,'totalTooSmallLineLineDistance'),t.seconds);
    end
    fprintf(f,'</table><p class="meta">阶段用时包括各自的稳定性复核，不含最终文字避让、原图写回和画布导出。</p>');
    if isfield(r,'movedNotes') && r.movedNotes>0
        fprintf(f,'<p>另平移 %d 处受遮挡的文字标注；重开后已核对文字、尺寸、块位置和各段折点。标注不计入包围盒面积。</p>',r.movedNotes);
    end
else
    fprintf(f,'</table><h2>候选比较</h2><table><tr><th>策略</th><th>结果</th><th>用时（秒）</th></tr>');
    for k=1:numel(r.trials), t=r.trials(k); fprintf(f,'<tr><td>%s</td><td>%s</td><td>%.3f</td></tr>',esc(t.strategy),esc(t.reason),t.seconds); end
    fprintf(f,'</table><p class="meta">上表按同一份输入图纸比较。候选用时仅包含该次尝试，不是完整预览耗时。</p>');
end
fprintf(f,'</html>');
end
function yes=exportDetail(folder)
% Crop only the exported Simulink pixels; keep both originals unaltered.
paths={fullfile(folder,'before.png'),fullfile(folder,'after.png')};
a=imfinfo(paths{1}); b=imfinfo(paths{2});
yes=min(a.Height/a.Width,b.Height/b.Width)>1.7;
if ~yes,return;end
rows=min([500,a.Height,b.Height]); strips=cell(1,2);
for k=1:2
    [im,map]=imread(paths{k}); im=im(1:rows,:,:);
    if ~isempty(map)
        im=uint8(round(255*ind2rgb(im,map)));
    elseif ismatrix(im)
        im=repmat(im,1,1,3);
    end
    if isa(im,'uint16'),im=uint8(round(double(im)/257));end
    strips{k}=im;
end
sep=repmat(uint8(160),rows,12,3);
imwrite([strips{1},sep,strips{2}],fullfile(folder,'detail.png'));
end

function s=esc(value)
s=char(string(value)); s=strrep(s,'&','&amp;'); s=strrep(s,'<','&lt;'); s=strrep(s,'>','&gt;'); s=strrep(s,'"','&quot;');
end

function v=metricText(s,name)
v='未测量';
if isstruct(s) && isfield(s,name) && isnumeric(s.(name)) && isscalar(s.(name)) && isfinite(s.(name))
    if strcmp(name,'layoutArea')
        v=sprintf('%.12g',s.(name));
    else
        v=sprintf('%.5g',s.(name));
    end
end
end
