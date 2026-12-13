function labels=noteSnapshot(scope)
% Compare exact annotation text, kind and bounds without retaining handles.
notes=find_system(scope,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','annotation');
labels=strings(numel(notes),1);
for k=1:numel(notes)
    a=get_param(notes(k),'Object');
    labels(k)=string(jsonencode({get_param(notes(k),'AnnotationType'),a.Text,a.Position}));
end
labels=sort(labels);
end
