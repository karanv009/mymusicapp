enum ActionType {
  play, add, next, previous, pause, resume, like, unlike, download,
  deleteCopy, clarify, playlist, shuffle, reshuffle, ordered, seek, repeat,
  repeatOff, clear, remove, replace, moveNext, insertNext, saveQueue
}

String normalize(String value) => value.toLowerCase()
    .replaceAll(RegExp(r'[.!?।]+$'), '')
    .replaceAll(RegExp(r'\s+'), ' ').trim();

class Command {
  final ActionType action;
  final String target;
  final List<String> names;
  const Command(this.action, {this.target = '', this.names = const []});

  static const phrases = <ActionType,String>{
    ActionType.next: 'next|next song|skip|agla|agla gaana|agla gana|agla gaana lagao|gaana badlo|next gaana lagao|अगला गाना|अगला गाना चलाओ',
    ActionType.previous: 'previous|previous song|pichla gana|pichla gaana|पिछला गाना',
    ActionType.pause: 'pause|pause music|pause the music|stop|roko|gaana roko|गाना रोक दो|रुको',
    ActionType.resume: 'play|resume|resume music|continue music|chalu karo|फिर से चालू करो',
    ActionType.like: 'like|like this|like this song|add to favourites|add to favorites|isko like karo|like this track|add this to favorites|add this to favourites|isko fav mai daalo|isko fav mein daalo|isko favourite mein daalo|favourite mein daalo|इसे पसंदीदा में डालो',
    ActionType.unlike: 'unlike|unlike this song|remove from favourites|remove from favorites|isko unlike karo|पसंदीदा से हटाओ',
    ActionType.download: 'download|download this|download this song|save this for offline listening|isko download karo|isko download kar lo|isko download kr lo|ye gaana download kar de|isko offline save karo|इसे डाउनलोड करो|यह गाना डाउनलोड करो',
    ActionType.deleteCopy: 'delete this download|delete downloaded copy|isko downloads se hata do|डाउनलोड से हटाओ',
    ActionType.clarify: 'delete|delete this|isko delete kar do|isko delete kr do|isko hata do|इसे हटा दो',
    ActionType.playlist: 'add to playlist|add this to playlist|isko playlist mein daalo|isko meri playlist mein daalo|प्लेलिस्ट में डालो',
    ActionType.shuffle: 'shuffle|shuffle the queue|shuffle karo|queue shuffle karo|शफल करो',
    ActionType.reshuffle: 'reshuffle|shuffle again|dobara shuffle karo|फिर से शफल करो',
    ActionType.ordered: 'shuffle off|turn off shuffle|shuffle band karo|शफल बंद करो',
    ActionType.repeat: 'repeat this|repeat this song|isko repeat karo|इसे दोहराओ',
    ActionType.repeatOff: 'repeat off|repeat band karo|रिपीट बंद करो',
    ActionType.clear: 'clear queue|clear the queue|queue clear karo|क्यू साफ करो',
    ActionType.saveQueue: 'save queue|save as playlist|playlist save karo|प्लेलिस्ट सेव करो',
  };

  static Command? parse(String raw) {
    final s = normalize(raw)
        .replaceAll(RegExp(r'\bkr\b'), 'kar')
        .replaceAll(RegExp(r'\bhta\b'), 'hata').replaceFirst(RegExp(r'^(?:bhai|please|could you|can you) +'), '')
        .replaceFirst(RegExp(r' (?:please|bhai)$'), '');
    if (s.isEmpty || s.length > 350) return null;
    for (final pair in phrases.entries) {
      if (pair.value.split('|').contains(s)) return Command(pair.key);
    }
    if (RegExp(r'\b(?:apk|uninstall|delete|open|install|calculate|maths?|weather|plus|minus|whatsapp|what|why|how|who|cancel)\b|डिलीट|मौसम|खोलो|जोड़ कितना|[=+]').hasMatch(s)) return null;
    RegExpMatch? match(String regex) => RegExp(regex).firstMatch(s);
    final seek = match(r'^(?:skip |go )?(forward|back|backward) (\d{1,3}) seconds?$') ??
        match(r'^(\d{1,3}) (?:seconds?|सेकंड) (aage|peeche|आगे|पीछे)(?: karo| करो)?$');
    if (seek != null) {
      final seconds=int.tryParse(seek[1]!) ?? int.parse(seek[2]!);
      final back=RegExp('back|peeche|पीछे').hasMatch(s);
      return Command(ActionType.seek,target:(back ? -seconds : seconds).toString());
    }
    final list = match(r'^add this (?:song )?to (.+) playlist$') ??
        match(r'^isko (.+) playlist (?:mein|me) (?:daalo|dalo)$');
    if (list != null) return Command(ActionType.playlist,target:list[1]!);
    final swap = match(r'^replace (.+?) with (.+)$') ??
        match(r'^(.+?) (?:ki jagah|(?:ko )?(?:queue (?:mai se |mein se |se ))?hata ke|hata kar|की जगह) (.+?) (?:lagao|daal do|laga do|चलाओ)$');
    if (swap != null) return Command(ActionType.replace,target:swap[1]!,names:[swap[2]!]);
    final remove = match(r'^remove (.+?)(?: from (?:the )?queue)?$') ??
        match(r'^(.+?) (?:ko )?(?:queue (?:mein|me|mai) se |queue se )?(?:hata do|hatao|हटाओ)$');
    if (remove != null) return Command(ActionType.remove,target:remove[1]!);
    final move = match(r'^move (.+?) (?:to )?next$') ??
        match(r'^(.+?) ko next (?:karo|lagao)$');
    if (move != null) return Command(ActionType.moveNext,target:move[1]!);
    final after = match(r'^play (.+) next$') ??
        match(r'^(?:iske baad|इसके बाद) (.+?) (?:lagao|bajao|चलाओ)$');
    if (after != null) return Command(ActionType.insertNext,names:[after[1]!]);
    final add = s.startsWith('add ') || s.endsWith(' add karo');
    final body = s.replaceFirst(RegExp(r'^(?:(?:make|create) (?:a )?playlist (?:of|with)|playlist banao|play|add|चलाओ) +'), '')
        .replaceFirst(RegExp(r' +(?:(?:ki |ka )?playlist (?:banao|bana do)|to (?:the )?queue|add karo|chalao|bajao|sunao|lagao|चलाओ|बजाओ|की प्लेलिस्ट बनाओ)$'), '');
    if (RegExp(r'^(?:remove|move|replace|add|queue|shuffle|download|skip|turn|isko|usko|vo|वो|इसे)(?: |$)').hasMatch(body)) return null;
    final names = body.split(RegExp(r'\s*,\s*| +(?:and|aur|phir|then|और|फिर) +'))
        .where((e)=>e.isNotEmpty).toSet().toList();
    if (names.isEmpty || names.length > 10) return null;
    return Command(add ? ActionType.add : ActionType.play,names:names);
  }
}
