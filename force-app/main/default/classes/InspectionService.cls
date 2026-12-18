/**
 * Receives inspection results from the external inspection tool (fictional, synthetic data).
 *
 * Safe for repeated messages: Message_Id__c is a unique external ID. A message ID that was seen
 * before returns "duplicate" with the original record and changes nothing.
 * Safe for out-of-order messages: an inspection is stored either way, but it only updates the
 * item when it is newer than the item's last applied inspection (Inspected_At__c compared with
 * Equipment_Item__c.Last_Inspection_At__c). A late, older message is stored with Applied = false.
 * Concurrent messages for the same item queue up on a row lock on the item (FOR UPDATE).
 *
 * Access: the sender's user creates Inspection__c in user mode, so the CareLoop Integration
 * permission set decides what it may write. The service then stamps Applied__c and the item's
 * last-inspection fields in system mode. Those three fields are owned by this service, and the
 * integration user gets no edit access to items at all.
 */
public with sharing class InspectionService {
  public static final String APPLIED = 'applied';
  public static final String STORED_NOT_APPLIED = 'stored_not_applied';
  public static final String DUPLICATE = 'duplicate';
  public static final String MISSING_INPUT = 'MISSING_INPUT';
  public static final String BAD_RESULT = 'BAD_RESULT';
  public static final String ITEM_NOT_FOUND = 'ITEM_NOT_FOUND';
  public static final String NO_ACCESS = 'NO_ACCESS';
  public static final String SAVE_FAILED = 'SAVE_FAILED';
  private static final String NO_READ = 'This user cannot read equipment items. Assign the CareLoop Integration permission set.';
  private static final String NO_CREATE = 'This user cannot create inspections. Assign the CareLoop Integration permission set.';
  public static final Set<String> RESULTS = new Set<String>{
    'Pass',
    'Fail',
    'Needs Repair'
  };

  public class Message {
    public String messageId;
    public String assetTag;
    public Datetime inspectedAt;
    public String result;
    public String notes;
    public String inspectorRef;
  }

  public class Outcome {
    public Boolean success = false;
    public String status;
    public String errorCode;
    public String message;
    public Id inspectionId;
  }

  public static List<Outcome> receive(List<Message> messages) {
    List<Entry> entries = new List<Entry>();
    for (Message m : messages) {
      entries.add(new Entry(m));
    }
    List<Entry> valid = open(entries);
    if (
      !Inspection__c.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
        .isCreateable()
    ) {
      failAll(valid, NO_CREATE);
      return outcomesOf(entries);
    }
    Map<String, Equipment_Item__c> itemsByTag;
    try {
      itemsByTag = lockItems(valid);
    } catch (QueryException e) {
      failAll(valid, NO_READ);
      return outcomesOf(entries);
    }
    // Look for earlier copies only after the lock, so a concurrent copy that just committed is seen.
    List<Entry> fresh = dropDuplicates(valid, existingByMessageId(valid));
    List<Entry> toSave = new List<Entry>();
    for (Entry e : fresh) {
      Equipment_Item__c item = itemsByTag.get(e.tag);
      if (item == null) {
        setError(
          e.outcome,
          ITEM_NOT_FOUND,
          'No item has asset tag ' + e.tag + '.'
        );
      } else {
        e.record = toRecord(e.message, item.Id);
        toSave.add(e);
      }
    }
    List<Entry> saved = save(toSave);
    applyNewest(itemsByTag.values(), saved);
    return outcomesOf(entries);
  }

  /** Validates each message and returns the ones worth processing. */
  private static List<Entry> open(List<Entry> entries) {
    List<Entry> valid = new List<Entry>();
    for (Entry e : entries) {
      String problem = problemWith(e.message);
      if (problem == null) {
        valid.add(e);
      } else {
        setError(
          e.outcome,
          problem.startsWith('result') ? BAD_RESULT : MISSING_INPUT,
          problem
        );
      }
    }
    return valid;
  }

  private static String problemWith(Message m) {
    if (
      m == null ||
      String.isBlank(m.messageId) ||
      String.isBlank(m.assetTag) ||
      m.inspectedAt == null ||
      String.isBlank(m.result)
    ) {
      return 'messageId, assetTag, inspectedAt and result are required.';
    }
    if (m.messageId.trim().length() > 80) {
      return 'messageId must be 80 characters or fewer.';
    }
    if (!RESULTS.contains(m.result)) {
      return 'result must be Pass, Fail or Needs Repair.';
    }
    if (m.inspectedAt > Datetime.now().addMinutes(5)) {
      return 'inspectedAt is in the future.';
    }
    return null;
  }

  private static Map<String, Equipment_Item__c> lockItems(List<Entry> entries) {
    Set<String> tags = new Set<String>();
    for (Entry e : entries) {
      tags.add(e.tag);
    }
    Map<String, Equipment_Item__c> byTag = new Map<String, Equipment_Item__c>();
    if (tags.isEmpty()) {
      return byTag;
    }
    for (Equipment_Item__c item : [
      SELECT Id, Asset_Tag__c, Last_Inspection_At__c
      FROM Equipment_Item__c
      WHERE Asset_Tag__c IN :tags
      WITH USER_MODE
      FOR UPDATE
    ]) {
      byTag.put(item.Asset_Tag__c, item);
    }
    return byTag;
  }

  private static Map<String, Inspection__c> existingByMessageId(
    List<Entry> entries
  ) {
    Set<String> ids = new Set<String>();
    for (Entry e : entries) {
      ids.add(e.key);
    }
    Map<String, Inspection__c> byId = new Map<String, Inspection__c>();
    for (Inspection__c ins : [
      SELECT Id, Message_Id__c
      FROM Inspection__c
      WHERE Message_Id__c IN :ids
      WITH SYSTEM_MODE
    ]) {
      byId.put(ins.Message_Id__c, ins);
    }
    return byId;
  }

  /** Marks messages seen before, or seen earlier in this batch, as duplicates. */
  private static List<Entry> dropDuplicates(
    List<Entry> entries,
    Map<String, Inspection__c> existing
  ) {
    List<Entry> fresh = new List<Entry>();
    Set<String> seen = new Set<String>();
    for (Entry e : entries) {
      if (existing.containsKey(e.key) || seen.contains(e.key)) {
        markDuplicate(e.outcome, existing.get(e.key));
      } else {
        seen.add(e.key);
        fresh.add(e);
      }
    }
    return fresh;
  }

  private static Inspection__c toRecord(Message m, Id itemId) {
    return new Inspection__c(
      Equipment_Item__c = itemId,
      Message_Id__c = m.messageId.trim(),
      Inspected_At__c = m.inspectedAt,
      Result__c = m.result,
      Notes__c = m.notes == null ? null : m.notes.left(2000),
      Inspector_Ref__c = m.inspectorRef == null
        ? null
        : m.inspectorRef.left(40),
      Received_On__c = Datetime.now()
    );
  }

  /** Inserts in user mode, so the sender's permissions apply. Returns the entries that saved. */
  private static List<Entry> save(List<Entry> entries) {
    List<Entry> saved = new List<Entry>();
    if (entries.isEmpty()) {
      return saved;
    }
    List<Inspection__c> records = new List<Inspection__c>();
    for (Entry e : entries) {
      records.add(e.record);
    }
    List<Database.SaveResult> results;
    try {
      results = Database.insert(records, false, AccessLevel.USER_MODE);
    } catch (Exception ex) {
      // For example a field the sender may not write: refuse the whole call, save nothing.
      failAll(entries, NO_CREATE + ' (' + ex.getMessage() + ')');
      return saved;
    }
    for (Integer i = 0; i < entries.size(); i++) {
      Entry e = entries[i];
      Database.SaveResult r = results[i];
      if (r.isSuccess()) {
        e.outcome.success = true;
        e.outcome.inspectionId = r.getId();
        setStatus(e.outcome, STORED_NOT_APPLIED);
        saved.add(e);
      } else if (
        r.getErrors()[0].getStatusCode() == StatusCode.DUPLICATE_VALUE
      ) {
        // A copy of the same message committed in another transaction at the same moment.
        markDuplicate(e.outcome, null);
      } else {
        setError(e.outcome, SAVE_FAILED, r.getErrors()[0].getMessage());
      }
    }
    return saved;
  }

  /** For each item, the newest saved inspection wins if it is newer than what the item has. */
  private static void applyNewest(
    List<Equipment_Item__c> items,
    List<Entry> saved
  ) {
    Map<Id, Entry> newestByItem = new Map<Id, Entry>();
    for (Entry e : saved) {
      Entry best = newestByItem.get(e.record.Equipment_Item__c);
      if (best == null || e.message.inspectedAt > best.message.inspectedAt) {
        newestByItem.put(e.record.Equipment_Item__c, e);
      }
    }
    List<Equipment_Item__c> itemUpdates = new List<Equipment_Item__c>();
    List<Inspection__c> appliedUpdates = new List<Inspection__c>();
    for (Equipment_Item__c item : items) {
      Entry e = newestByItem.get(item.Id);
      if (
        e == null || !isNewer(e.message.inspectedAt, item.Last_Inspection_At__c)
      ) {
        continue;
      }
      itemUpdates.add(
        new Equipment_Item__c(
          Id = item.Id,
          Last_Inspection_At__c = e.message.inspectedAt,
          Last_Inspected_On__c = e.message.inspectedAt.date(),
          Last_Inspection_Result__c = e.message.result
        )
      );
      appliedUpdates.add(
        new Inspection__c(Id = e.outcome.inspectionId, Applied__c = true)
      );
      setStatus(e.outcome, APPLIED);
    }
    update as system itemUpdates;
    update as system appliedUpdates;
  }

  private static Boolean isNewer(Datetime candidate, Datetime current) {
    return current == null || candidate > current;
  }

  private static void setStatus(Outcome o, String status) {
    o.status = status;
    o.message = status == APPLIED
      ? 'Stored and applied to the item.'
      : 'Stored, but a newer inspection was already applied to this item, so the item was not changed.';
  }

  private static void markDuplicate(Outcome o, Inspection__c original) {
    o.success = true;
    o.status = DUPLICATE;
    o.inspectionId = original == null ? null : original.Id;
    o.message = 'This message ID was already received. Nothing changed.';
  }

  private static void setError(Outcome o, String code, String message) {
    o.success = false;
    o.errorCode = code;
    o.message = message;
  }

  private static void failAll(List<Entry> entries, String message) {
    for (Entry e : entries) {
      setError(e.outcome, NO_ACCESS, message);
    }
  }

  private static List<Outcome> outcomesOf(List<Entry> entries) {
    List<Outcome> outcomes = new List<Outcome>();
    for (Entry e : entries) {
      outcomes.add(e.outcome);
    }
    return outcomes;
  }

  /** One incoming message and what happened to it. */
  private class Entry {
    final Message message;
    final Outcome outcome = new Outcome();
    final String key;
    final String tag;
    Inspection__c record;

    Entry(Message m) {
      this.message = m;
      this.key = m == null || m.messageId == null ? null : m.messageId.trim();
      this.tag = m == null || m.assetTag == null ? null : m.assetTag.trim();
    }
  }
}
