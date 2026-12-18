/**
 * Saves relay notices as Recall_Notice__c records, keyed by the feed's NID. Upserting on the
 * unique external ID means importing the same notice twice updates it instead of duplicating it.
 *
 * System mode: recall notices are reference data written only by the background sync job. Staff
 * and reviewers have read-only access, and the job must work whoever enqueued it. Only this
 * object is written in system mode, and every value is cleaned first.
 */
public with sharing class RecallImportService {
  public static final String OFFICIAL_PREFIX = 'https://recalls-rappels.canada.ca/';

  public class ImportResult {
    public Integer created = 0;
    public Integer updated = 0;
    public Integer skipped = 0;
    public Integer failed = 0;
    public List<String> errors = new List<String>();
  }

  public static ImportResult importNotices(
    List<RecallRelayClient.NoticeDto> notices
  ) {
    ImportResult result = new ImportResult();
    Map<String, Recall_Notice__c> byNid = new Map<String, Recall_Notice__c>();
    Datetime now = Datetime.now();
    for (
      RecallRelayClient.NoticeDto dto : notices == null
        ? new List<RecallRelayClient.NoticeDto>()
        : notices
    ) {
      String nid = clean(dto == null ? null : dto.nid, 20);
      if (nid == null || !Pattern.matches('[0-9A-Za-z-]{1,20}', nid)) {
        result.skipped++;
        continue;
      }
      String title = clean(dto.title, 255);
      byNid.put(
        nid,
        new Recall_Notice__c(
          NID__c = nid,
          Name = (title == null ? 'Notice ' + nid : title).left(80),
          Title__c = title,
          Product__c = clean(dto.product, 255),
          Issue__c = clean(dto.issue, 255),
          Category__c = clean(dto.category, 255),
          Recall_Class__c = clean(dto.recallClass, 40),
          Source_URL__c = officialUrl(dto.url),
          Last_Updated__c = parseDate(dto.lastUpdated),
          Archived__c = dto.archived == true,
          Imported_On__c = now
        )
      );
    }
    if (byNid.isEmpty()) {
      return result;
    }
    List<Recall_Notice__c> rows = byNid.values();
    List<Database.UpsertResult> saved = Database.upsert(
      rows,
      Recall_Notice__c.NID__c,
      false,
      AccessLevel.SYSTEM_MODE
    );
    for (Integer i = 0; i < saved.size(); i++) {
      Database.UpsertResult r = saved[i];
      if (r.isSuccess()) {
        if (r.isCreated()) {
          result.created++;
        } else {
          result.updated++;
        }
      } else {
        result.failed++;
        result.errors.add(
          rows[i].NID__c + ': ' + r.getErrors()[0].getMessage()
        );
      }
    }
    return result;
  }

  @TestVisible
  static String clean(String value, Integer maxLength) {
    if (value == null) {
      return null;
    }
    String s = value.normalizeSpace();
    return String.isBlank(s) ? null : s.left(maxLength);
  }

  @TestVisible
  static String officialUrl(String value) {
    String s = clean(value, 255);
    return (s != null &&
      s.startsWithIgnoreCase(OFFICIAL_PREFIX) &&
      !s.contains(' '))
      ? s
      : null;
  }

  private static Date parseDate(String value) {
    try {
      return String.isBlank(value) ? null : Date.valueOf(value.trim());
    } catch (TypeException e) {
      return null;
    }
  }
}
