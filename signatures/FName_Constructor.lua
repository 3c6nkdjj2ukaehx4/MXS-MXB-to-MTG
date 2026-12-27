-- Where FName::FName(const TCHAR*) is in Motocross The Game. UE4SS cannot find it by itself.
--
-- The start of the function: it measures the wide string and notes whether it is plain ASCII.
function Register()
    return "40 53 48 83 EC 30 4C 8B C2 48 89 54 24 ?? 45 33 C9 48 8B D9 41 8B D1 49 8B C0 4D 85 C0 74 ?? 66 41 39 10 74 ??"
end

function OnMatchFound(MatchAddress)
    return MatchAddress
end
