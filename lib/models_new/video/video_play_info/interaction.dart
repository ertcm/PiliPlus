class Interaction {
  HistoryNode? historyNode;
  int? graphVersion;

  Interaction({
    this.historyNode,
    this.graphVersion,
  });

  factory Interaction.fromJson(Map<String, dynamic> json) => Interaction(
    historyNode: switch (json['history_node']) {
      final Map<String, dynamic> node => HistoryNode.fromJson(node),
      _ => null,
    },
    graphVersion: int.tryParse(json['graph_version'].toString()),
  );
}

class HistoryNode {
  int? nodeId;
  String? title;
  int? cid;

  HistoryNode({
    this.nodeId,
    this.title,
    this.cid,
  });

  factory HistoryNode.fromJson(Map<String, dynamic> json) => HistoryNode(
    nodeId: int.tryParse(json['node_id'].toString()),
    title: json['title'] is String ? json['title'] : null,
    cid: int.tryParse(json['cid'].toString()),
  );
}
