/**
 * Suggests which equipment models a recall notice might be about. The feed only has a general
 * product name, with no separate model or lot fields, so this is a text match and can be wrong.
 * It never changes an item. It creates Recall_Match__c records in "Pending Review" with a score
 * and a plain-language reason, and a person must confirm each one against the official notice.
 *
 * Score (0 to 100):
 *   40  the manufacturer's brand word appears in the notice title or product
 *   40  share of the model name's words that appear (for example 2 of 3 words = 27)
 *   20  a word for the model's category appears (for example "rollator" or "commode")
 * Archived notices are skipped. Matches below Loan_Policy__mdt.Match_Threshold__c are not saved.
 *
 * System mode: matches are created by the background import, whoever started it. Reviewers
 * then work on them in user mode.
 */
public with sharing class RecallMatchService {
  @TestVisible
  static final Map<String, List<String>> CATEGORY_WORDS = new Map<String, List<String>>{
    'Wheelchair' => new List<String>{ 'wheelchair' },
    'Walker' => new List<String>{ 'walker' },
    'Rollator' => new List<String>{ 'rollator' },
    'Bath Seat' => new List<String>{ 'bath', 'tub', 'bathtub' },
    'Shower Commode' => new List<String>{ 'commode', 'shower' },
    'Transfer Bench' => new List<String>{ 'transfer', 'bench' }
  };
  private static final Set<String> STOP_WORDS = new Set<String>{
    'the',
    'and',
    'for',
    'with',
    'of',
    'an',
    'in',
    'on',
    'to',
    'by',
    'from',
    'model',
    'models',
    'recall'
  };

  public class Score {
    public Integer value = 0;
    public List<String> reasons = new List<String>();
  }

  /** Scores the notices against every model and saves new matches at or above the threshold. */
  public static Integer matchNotices(Set<Id> noticeIds) {
    if (noticeIds == null || noticeIds.isEmpty()) {
      return 0;
    }
    List<Recall_Notice__c> notices = [
      SELECT Id, NID__c, Title__c, Product__c, Archived__c
      FROM Recall_Notice__c
      WHERE Id IN :noticeIds AND Archived__c = FALSE
      WITH SYSTEM_MODE
    ];
    List<Equipment_Model__c> models = [
      SELECT Id, Manufacturer__c, Model_Name__c, Category__c
      FROM Equipment_Model__c
      WITH SYSTEM_MODE
      ORDER BY Name
      LIMIT 2000
    ];
    Map<String, Recall_Match__c> candidates = new Map<String, Recall_Match__c>();
    for (Recall_Notice__c notice : notices) {
      addCandidates(notice, models, candidates);
    }
    removeExisting(candidates);
    if (!candidates.isEmpty()) {
      insert as system candidates.values();
    }
    return candidates.size();
  }

  private static void addCandidates(
    Recall_Notice__c notice,
    List<Equipment_Model__c> models,
    Map<String, Recall_Match__c> candidates
  ) {
    Integer threshold = LoanPolicySelector.matchThreshold();
    Set<String> words = tokens(
      (notice.Title__c ?? '') + ' ' + (notice.Product__c ?? '')
    );
    for (Equipment_Model__c model : models) {
      Score s = score(words, model);
      if (s.value < threshold) {
        continue;
      }
      String key = notice.NID__c + '-' + model.Id;
      candidates.put(
        key,
        new Recall_Match__c(
          Recall_Notice__c = notice.Id,
          Equipment_Model__c = model.Id,
          Match_Score__c = s.value,
          Match_Reason__c = String.join(s.reasons, '\n'),
          Review_Status__c = 'Pending Review',
          Match_Key__c = key
        )
      );
    }
  }

  /** Never touch a pair that already exists: a reviewer may have decided it. */
  private static void removeExisting(Map<String, Recall_Match__c> candidates) {
    if (candidates.isEmpty()) {
      return;
    }
    Set<String> keys = candidates.keySet();
    for (Recall_Match__c existing : [
      SELECT Match_Key__c
      FROM Recall_Match__c
      WHERE Match_Key__c IN :keys
      WITH SYSTEM_MODE
    ]) {
      candidates.remove(existing.Match_Key__c);
    }
  }

  public static Score score(Set<String> noticeWords, Equipment_Model__c model) {
    Score s = new Score();
    scoreBrand(noticeWords, model, s);
    scoreModelName(noticeWords, model, s);
    scoreCategory(noticeWords, model, s);
    s.value = Math.min(s.value, 100);
    s.reasons.add(
      'Text match only. Confirm the model, serial or lot against the official notice before acting.'
    );
    return s;
  }

  private static void scoreBrand(
    Set<String> noticeWords,
    Equipment_Model__c model,
    Score s
  ) {
    List<String> brand = wordList(model.Manufacturer__c);
    String brandWord = brand.isEmpty() ? null : brand[0];
    if (brandWord != null && noticeWords.contains(brandWord)) {
      s.value += 40;
      s.reasons.add(
        'Manufacturer word "' + brandWord + '" appears in the notice (+40).'
      );
    } else {
      s.reasons.add(
        'Manufacturer "' +
          model.Manufacturer__c +
          '" does not appear in the notice (+0).'
      );
    }
  }

  private static void scoreModelName(
    Set<String> noticeWords,
    Equipment_Model__c model,
    Score s
  ) {
    Set<String> modelWords = tokens(model.Model_Name__c);
    if (modelWords.isEmpty()) {
      return;
    }
    List<String> foundWords = new List<String>();
    for (String w : modelWords) {
      if (noticeWords.contains(w)) {
        foundWords.add(w);
      }
    }
    Integer found = foundWords.size();
    Integer points = (Integer) Math.round(40.0 * found / modelWords.size());
    s.value += points;
    String matched = found > 0
      ? ' (' + String.join(foundWords, ', ') + ')'
      : '';
    s.reasons.add(
      found +
        ' of ' +
        modelWords.size() +
        ' model name words match' +
        matched +
        ' (+' +
        points +
        ').'
    );
  }

  private static void scoreCategory(
    Set<String> noticeWords,
    Equipment_Model__c model,
    Score s
  ) {
    List<String> categoryWords = CATEGORY_WORDS.get(model.Category__c);
    Set<String> hits = categoryWords == null
      ? new Set<String>()
      : new Set<String>(categoryWords);
    hits.retainAll(noticeWords);
    if (!hits.isEmpty()) {
      s.value += 20;
      s.reasons.add(
        'A ' + model.Category__c + ' word appears in the notice (+20).'
      );
    } else {
      s.reasons.add('No ' + model.Category__c + ' word in the notice (+0).');
    }
  }

  /** Lower case words without punctuation or stop words. A trailing plural "s" is removed. */
  public static Set<String> tokens(String text) {
    return new Set<String>(wordList(text));
  }

  /** Same words as tokens(), in the order they appear. */
  private static List<String> wordList(String text) {
    List<String> result = new List<String>();
    if (String.isBlank(text)) {
      return result;
    }
    for (
      String raw : text.toLowerCase().replaceAll('[^a-z0-9 ]', ' ').split(' ')
    ) {
      String w = raw.trim();
      if (w.length() > 3 && w.endsWith('s') && !w.endsWith('ss')) {
        w = w.removeEnd('s');
      }
      if (w.length() >= 2 && !STOP_WORDS.contains(w)) {
        result.add(w);
      }
    }
    return result;
  }
}
