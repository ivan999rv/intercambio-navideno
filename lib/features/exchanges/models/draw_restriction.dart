typedef DrawRestriction = ({String giverId, String recipientId});

extension DrawRestrictionKey on DrawRestriction {
  String get documentId {
    String escape(String id) =>
        id.replaceAll('%', '%25').replaceAll('~', '%7E');
    return '${escape(giverId)}~${escape(recipientId)}';
  }
}
